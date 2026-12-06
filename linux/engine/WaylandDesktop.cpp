#include "WaylandCapture.h"

#include <gio/gio.h>
#include <gio/gunixfdlist.h>
#include <libei.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <unistd.h>

#include <cctype>
#include <cstdio>
#include <csignal>
#include <cstdlib>
#include <dirent.h>
#include <sys/wait.h>

#ifdef OSMIUM_XKBCOMMON
#include <xkbcommon/xkbcommon.h>
#endif

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <mutex>
#include <string_view>
#include <utility>

namespace osmium::linux_desktop {
namespace {
constexpr char kPortal[] = "org.freedesktop.portal.Desktop";
constexpr char kPortalPath[] = "/org/freedesktop/portal/desktop";
constexpr char kRemoteDesktop[] = "org.freedesktop.portal.RemoteDesktop";
constexpr char kScreenCast[] = "org.freedesktop.portal.ScreenCast";
constexpr char kPortalSession[] = "org.freedesktop.portal.Session";
constexpr guint32 kPointerAndKeyboard = 3;
constexpr std::array<uint32_t, 5> kButtons{BTN_LEFT, BTN_MIDDLE, BTN_RIGHT, BTN_SIDE, BTN_EXTRA};

// PC set-1 (Windows) scan code -> Linux evdev key code. The two are not the
// same numbering: letters in particular live at different positions in evdev,
// so a scan code cannot be used as an evdev code directly.
constexpr uint32_t kSet1Base[0x59] = {
    /* 0x00 */ 0,
    /* 0x01 */ KEY_ESC,
    /* 0x02 */ KEY_1,     /* 0x03 */ KEY_2,     /* 0x04 */ KEY_3,
    /* 0x05 */ KEY_4,     /* 0x06 */ KEY_5,     /* 0x07 */ KEY_6,
    /* 0x08 */ KEY_7,     /* 0x09 */ KEY_8,     /* 0x0A */ KEY_9,
    /* 0x0B */ KEY_0,
    /* 0x0C */ KEY_MINUS, /* 0x0D */ KEY_EQUAL, /* 0x0E */ KEY_BACKSPACE,
    /* 0x0F */ KEY_TAB,
    /* 0x10 */ KEY_Q,     /* 0x11 */ KEY_W,     /* 0x12 */ KEY_E,
    /* 0x13 */ KEY_R,     /* 0x14 */ KEY_T,     /* 0x15 */ KEY_Y,
    /* 0x16 */ KEY_U,     /* 0x17 */ KEY_I,     /* 0x18 */ KEY_O,
    /* 0x19 */ KEY_P,     /* 0x1A */ KEY_LEFTBRACE, /* 0x1B */ KEY_RIGHTBRACE,
    /* 0x1C */ KEY_ENTER, /* 0x1D */ KEY_LEFTCTRL,
    /* 0x1E */ KEY_A,     /* 0x1F */ KEY_S,     /* 0x20 */ KEY_D,
    /* 0x21 */ KEY_F,     /* 0x22 */ KEY_G,     /* 0x23 */ KEY_H,
    /* 0x24 */ KEY_J,     /* 0x25 */ KEY_K,     /* 0x26 */ KEY_L,
    /* 0x27 */ KEY_SEMICOLON, /* 0x28 */ KEY_APOSTROPHE,
    /* 0x29 */ KEY_GRAVE, /* 0x2A */ KEY_LEFTSHIFT, /* 0x2B */ KEY_BACKSLASH,
    /* 0x2C */ KEY_Z,     /* 0x2D */ KEY_X,     /* 0x2E */ KEY_C,
    /* 0x2F */ KEY_V,     /* 0x30 */ KEY_B,     /* 0x31 */ KEY_N,
    /* 0x32 */ KEY_M,     /* 0x33 */ KEY_COMMA, /* 0x34 */ KEY_DOT,
    /* 0x35 */ KEY_SLASH,
    /* 0x36 */ KEY_RIGHTSHIFT, /* 0x37 */ KEY_KPASTERISK,
    /* 0x38 */ KEY_LEFTALT, /* 0x39 */ KEY_SPACE, /* 0x3A */ KEY_CAPSLOCK,
    /* 0x3B */ KEY_F1,    /* 0x3C */ KEY_F2,    /* 0x3D */ KEY_F3,
    /* 0x3E */ KEY_F4,    /* 0x3F */ KEY_F5,    /* 0x40 */ KEY_F6,
    /* 0x41 */ KEY_F7,    /* 0x42 */ KEY_F8,    /* 0x43 */ KEY_F9,
    /* 0x44 */ KEY_F10,
    /* 0x45 */ KEY_NUMLOCK, /* 0x46 */ KEY_SCROLLLOCK,
    /* 0x47 */ KEY_KP7,   /* 0x48 */ KEY_KP8,   /* 0x49 */ KEY_KP9,
    /* 0x4A */ KEY_KPMINUS,
    /* 0x4B */ KEY_KP4,   /* 0x4C */ KEY_KP5,   /* 0x4D */ KEY_KP6,
    /* 0x4E */ KEY_KPPLUS,
    /* 0x4F */ KEY_KP1,   /* 0x50 */ KEY_KP2,   /* 0x51 */ KEY_KP3,
    /* 0x52 */ KEY_KP0,   /* 0x53 */ KEY_KPDOT,
    /* 0x54 */ 0,         /* 0x55 */ 0,
    /* 0x56 */ KEY_102ND,
    /* 0x57 */ KEY_F11,   /* 0x58 */ KEY_F12,
};

// Letters keep their set-1 (== evdev) positions but are not contiguous in
// evdev, so they need a lookup table.
constexpr uint32_t kLetterEvdev[26] = {
    KEY_A, KEY_B, KEY_C, KEY_D, KEY_E, KEY_F, KEY_G, KEY_H, KEY_I, KEY_J,
    KEY_K, KEY_L, KEY_M, KEY_N, KEY_O, KEY_P, KEY_Q, KEY_R, KEY_S, KEY_T,
    KEY_U, KEY_V, KEY_W, KEY_X, KEY_Y, KEY_Z,
};

/// Maps an ASCII code point to its US-layout evdev key code and reports
/// whether Shift has to be held. Full-width punctuation and curly quotes are
/// not mapped: a US layout has no key for them (Shift+comma is "<"), so they
/// are pasted through the clipboard instead.
uint32_t AsciiEvdevKey(uint32_t codePoint, bool& shift) {
    shift = false;
    if (codePoint >= 'a' && codePoint <= 'z') return kLetterEvdev[codePoint - 'a'];
    if (codePoint >= 'A' && codePoint <= 'Z') {
        shift = true;
        return kLetterEvdev[codePoint - 'A'];
    }
    // The digit keys are not contiguous either: KEY_1..KEY_9 are 2..10 and
    // KEY_0 is 11.
    if (codePoint >= '1' && codePoint <= '9') return KEY_1 + (codePoint - '1');
    if (codePoint == '0') return KEY_0;
    // Punctuation on a US layout: the shifted character shares the key of the
    // unshifted one, so the table carries whether Shift is needed.
    struct Pair { uint32_t ch; uint32_t code; bool shift; };
    static constexpr Pair kPairs[] = {
        {' ', KEY_SPACE, false},     {'!', KEY_1, true},
        {'"', KEY_APOSTROPHE, true}, {'#', KEY_3, true},
        {'$', KEY_4, true},          {'%', KEY_5, true},
        {'&', KEY_7, true},          {'\'', KEY_APOSTROPHE, false},
        {'(', KEY_9, true},          {')', KEY_0, true},
        {'*', KEY_8, true},          {'+', KEY_EQUAL, true},
        {',', KEY_COMMA, false},     {'-', KEY_MINUS, false},
        {'.', KEY_DOT, false},       {'/', KEY_SLASH, false},
        {':', KEY_SEMICOLON, true},  {';', KEY_SEMICOLON, false},
        {'<', KEY_COMMA, true},      {'=', KEY_EQUAL, false},
        {'>', KEY_DOT, true},        {'?', KEY_SLASH, true},
        {'@', KEY_2, true},          {'[', KEY_LEFTBRACE, false},
        {'\\', KEY_BACKSLASH, false}, {']', KEY_RIGHTBRACE, false},
        {'^', KEY_6, true},          {'_', KEY_MINUS, true},
        {'`', KEY_GRAVE, false},     {'{', KEY_LEFTBRACE, true},
        {'|', KEY_BACKSLASH, true},  {'}', KEY_RIGHTBRACE, true},
        {'~', KEY_GRAVE, true},
    };
    for (const auto& pair : kPairs) {
        if (pair.ch == codePoint) {
            shift = pair.shift;
            return pair.code;
        }
    }
    switch (codePoint) {
    case '\n': case '\r': return KEY_ENTER;
    case '\t': return KEY_TAB;
    case '\b': return KEY_BACKSPACE;
    case 0x1B: return KEY_ESC;
    default: return 0;
    }
}

/// The xclip process that currently owns the X11 clipboard. xclip has to stay
/// alive to own the selection, so it is started detached and fed through a
/// pipe. Using xclip (an X11 client) instead of wl-copy keeps the paste from
/// creating a Wayland surface, which would flash a window on the desktop.
pid_t g_clipboardOwner = -1;

/// Reads the clipboard back and compares it with [text].
bool ClipboardHolds(const std::string& text) {
    FILE* pipe = ::popen("xclip -selection clipboard -o 2>/dev/null", "r");
    if (!pipe) return false;
    std::string current;
    char buffer[256];
    while (std::fgets(buffer, sizeof(buffer), pipe)) current += buffer;
    ::pclose(pipe);
    while (!current.empty() && (current.back() == '\n' || current.back() == '\r'))
        current.pop_back();
    return current == text;
}

/// Kills every xclip process so that no stale owner keeps holding the
/// clipboard. An owner left over from an earlier paste would make the next
/// Ctrl+V deliver the text of that earlier paste.
void KillClipboardOwners() {
    if (g_clipboardOwner > 0) {
        ::kill(g_clipboardOwner, SIGKILL);
        g_clipboardOwner = -1;
    }
    DIR* proc = ::opendir("/proc");
    if (!proc) return;
    while (const dirent* entry = ::readdir(proc)) {
        if (entry->d_type != DT_DIR && !std::isdigit(entry->d_name[0])) continue;
        const std::string commPath = std::string("/proc/") + entry->d_name + "/comm";
        FILE* comm = ::fopen(commPath.c_str(), "r");
        if (!comm) continue;
        char name[64] = {0};
        if (std::fgets(name, sizeof(name), comm)) {
            std::string trimmed(name);
            while (!trimmed.empty() && (trimmed.back() == '\n' || trimmed.back() == ' '))
                trimmed.pop_back();
            if (trimmed == "xclip") {
                // Kill directly: the previous owner has to be gone before the
                // new one can claim the selection.
                ::kill(static_cast<pid_t>(std::atoi(entry->d_name)), SIGKILL);
            }
        }
        ::fclose(comm);
    }
    ::closedir(proc);
}

/// Copies text to the clipboard and waits until it really holds [text].
bool PasteViaClipboard(const std::string& text) {
    if (text.empty()) return false;
    KillClipboardOwners();
    // Reap the children of earlier copies so they do not pile up as zombies.
    while (::waitpid(-1, nullptr, WNOHANG) > 0) { /* reap */ }
    int pipeFds[2];
    if (::pipe(pipeFds) != 0) return false;
    const pid_t pid = ::fork();
    if (pid < 0) {
        ::close(pipeFds[0]);
        ::close(pipeFds[1]);
        return false;
    }
    if (pid == 0) {
        // Child: feed the text to xclip, which then owns the X11 selection.
        ::close(pipeFds[1]);
        ::dup2(pipeFds[0], STDIN_FILENO);
        ::close(pipeFds[0]);
        const char* argv[] = {"xclip", "-selection", "clipboard", "-i", nullptr};
        ::execvp("xclip", const_cast<char* const*>(argv));
        ::_exit(127);
    }
    ::close(pipeFds[0]);
    ssize_t written = 0;
    while (written < static_cast<ssize_t>(text.size())) {
        const ssize_t chunk = ::write(pipeFds[1], text.data() + written, text.size() - written);
        if (chunk <= 0) break;
        written += chunk;
    }
    ::close(pipeFds[1]);
    if (written != static_cast<ssize_t>(text.size())) {
        ::kill(pid, SIGKILL);
        int status = 0;
        ::waitpid(pid, &status, 0);
        return false;
    }
    // xclip forks itself into the background: the process we started exits
    // right away while a child keeps owning the selection.
    for (int attempt = 0; attempt < 60; ++attempt) {
        ::usleep(2 * 1000);
        int status = 0;
        if (::waitpid(pid, &status, WNOHANG) == pid) {
            // The parent exited as expected; the child owns the selection.
            break;
        }
    }
    // Find the process that actually owns the clipboard now.
    DIR* proc = ::opendir("/proc");
    if (proc) {
        while (const dirent* entry = ::readdir(proc)) {
            if (entry->d_type != DT_DIR && !std::isdigit(entry->d_name[0])) continue;
            const std::string commPath = std::string("/proc/") + entry->d_name + "/comm";
            FILE* comm = ::fopen(commPath.c_str(), "r");
            if (!comm) continue;
            char name[64] = {0};
            if (std::fgets(name, sizeof(name), comm)) {
                std::string trimmed(name);
                while (!trimmed.empty() && (trimmed.back() == '\n' || trimmed.back() == ' '))
                    trimmed.pop_back();
                if (trimmed == "xclip") {
                    g_clipboardOwner = static_cast<pid_t>(std::atoi(entry->d_name));
                    break;
                }
            }
            ::fclose(comm);
        }
        ::closedir(proc);
    }
    // Read the clipboard back and make sure it holds exactly what we wrote.
    // Without this a leftover owner could still answer Ctrl+V with the text of
    // an earlier paste.
    for (int attempt = 0; attempt < 25; ++attempt) {
        ::usleep(4 * 1000);
        if (ClipboardHolds(text)) {
            g_message("Osmium paste: clipboard verified, owner pid=%d",
                      static_cast<int>(g_clipboardOwner));
            return true;
        }
    }
    g_message("Osmium paste: clipboard holds unexpected content, skipping paste");
    return false;
}

uint32_t EvdevKey(uint16_t vk, uint16_t scan, bool extended) {
    if (vk == 0x13) return KEY_PAUSE;
    if (vk == 0x2c) return KEY_SYSRQ;
    if (extended || (scan & 0xff00) == 0xe000) {
        switch (scan & 0xff) {
        case 0x1c: return KEY_KPENTER;
        case 0x1d: return KEY_RIGHTCTRL;
        case 0x35: return KEY_KPSLASH;
        case 0x38: return KEY_RIGHTALT;
        case 0x47: return KEY_HOME;
        case 0x48: return KEY_UP;
        case 0x49: return KEY_PAGEUP;
        case 0x4b: return KEY_LEFT;
        case 0x4d: return KEY_RIGHT;
        case 0x4f: return KEY_END;
        case 0x50: return KEY_DOWN;
        case 0x51: return KEY_PAGEDOWN;
        case 0x52: return KEY_INSERT;
        case 0x53: return KEY_DELETE;
        case 0x5b: return KEY_LEFTMETA;
        case 0x5c: return KEY_RIGHTMETA;
        case 0x5d: return KEY_COMPOSE;
        default: break;
        }
    } else if (scan > 0 && scan < sizeof(kSet1Base) / sizeof(kSet1Base[0])) {
        // A scan code is a PC set-1 code, not an evdev code: translate it.
        const uint32_t code = kSet1Base[scan];
        if (code) return code;
    }
    constexpr std::array<uint32_t, 26> letters{KEY_A, KEY_B, KEY_C, KEY_D, KEY_E, KEY_F,
        KEY_G, KEY_H, KEY_I, KEY_J, KEY_K, KEY_L, KEY_M, KEY_N, KEY_O, KEY_P, KEY_Q,
        KEY_R, KEY_S, KEY_T, KEY_U, KEY_V, KEY_W, KEY_X, KEY_Y, KEY_Z};
    if (vk >= 'A' && vk <= 'Z') return letters[vk - 'A'];
    if (vk >= '1' && vk <= '9') return KEY_1 + vk - '1';
    if (vk >= 0x70 && vk <= 0x79) return KEY_F1 + vk - 0x70;
    if (vk >= 0x7a && vk <= 0x7b) return KEY_F11 + vk - 0x7a;
    if (vk >= 0x7c && vk <= 0x87) return KEY_F13 + vk - 0x7c;
    switch (vk) {
    case '0': return KEY_0;
    case 0x08: return KEY_BACKSPACE;
    case 0x09: return KEY_TAB;
    case 0x0d: return extended ? KEY_KPENTER : KEY_ENTER;
    case 0x10: case 0xa0: return KEY_LEFTSHIFT;
    case 0xa1: return KEY_RIGHTSHIFT;
    case 0x11: return extended ? KEY_RIGHTCTRL : KEY_LEFTCTRL;
    case 0xa2: return KEY_LEFTCTRL;
    case 0xa3: return KEY_RIGHTCTRL;
    case 0x12: return extended ? KEY_RIGHTALT : KEY_LEFTALT;
    case 0xa4: return KEY_LEFTALT;
    case 0xa5: return KEY_RIGHTALT;
    case 0x14: return KEY_CAPSLOCK;
    case 0x1b: return KEY_ESC;
    case 0x20: return KEY_SPACE;
    case 0x21: return KEY_PAGEUP;
    case 0x22: return KEY_PAGEDOWN;
    case 0x23: return KEY_END;
    case 0x24: return KEY_HOME;
    case 0x25: return KEY_LEFT;
    case 0x26: return KEY_UP;
    case 0x27: return KEY_RIGHT;
    case 0x28: return KEY_DOWN;
    case 0x2d: return KEY_INSERT;
    case 0x2e: return KEY_DELETE;
    case 0x5b: return KEY_LEFTMETA;
    case 0x5c: return KEY_RIGHTMETA;
    case 0x5d: return KEY_COMPOSE;
    case 0x90: return KEY_NUMLOCK;
    case 0x91: return KEY_SCROLLLOCK;
    case 0xba: return KEY_SEMICOLON;
    case 0xbb: return KEY_EQUAL;
    case 0xbc: return KEY_COMMA;
    case 0xbd: return KEY_MINUS;
    case 0xbe: return KEY_DOT;
    case 0xbf: return KEY_SLASH;
    case 0xc0: return KEY_GRAVE;
    case 0xdb: return KEY_LEFTBRACE;
    case 0xdc: return KEY_BACKSLASH;
    case 0xdd: return KEY_RIGHTBRACE;
    case 0xde: return KEY_APOSTROPHE;
    case 0xe2: return KEY_102ND;
    default: return 0;
    }
}

class EisInput {
public:
    ~EisInput() {
        for (auto* device : devices_) ei_device_unref(device);
        if (context_) ei_unref(context_);
    }

    bool Open(int fd) {
        if (fd < 0) return false;
        context_ = ei_new_sender(nullptr);
        if (!context_) {
            close(fd);
            return false;
        }
        ei_configure_name(context_, "Osmium");
        return ei_setup_backend_fd(context_, fd) == 0;
    }

    bool WaitForDevices() {
        const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(2);
        std::lock_guard lock(mutex_);
        do {
            Dispatch();
            if (Device(EI_DEVICE_CAP_KEYBOARD) && Device(EI_DEVICE_CAP_POINTER_ABSOLUTE) &&
                Device(EI_DEVICE_CAP_BUTTON)) return true;
            if (disconnected_) break;
            pollfd fd{ei_get_fd(context_), POLLIN, 0};
            poll(&fd, 1, 20);
        } while (std::chrono::steady_clock::now() < deadline);
        return false;
    }

    bool Connected() const { return !disconnected_.load(); }

    void Move(const PortalMonitor& monitor, bool absolute, double x, double y, bool singleMonitor) {
        std::lock_guard lock(mutex_);
        Dispatch();
        if (!absolute) {
            if (auto* device = Device(EI_DEVICE_CAP_POINTER)) {
                ei_device_pointer_motion(device, x, y);
                Frame(device);
            }
            return;
        }
        ei_device* matchedDevice = nullptr;
        ei_region* matchedRegion = nullptr;
        for (auto* device : devices_) {
            if (!ei_device_has_capability(device, EI_DEVICE_CAP_POINTER_ABSOLUTE)) continue;
            for (size_t i = 0; auto* region = ei_device_get_region(device, i); ++i) {
                const char* mappingId = ei_region_get_mapping_id(region);
                if (mappingId && !monitor.mappingId.empty() && monitor.mappingId == mappingId) {
                    AbsoluteMove(device, region, x, y);
                    return;
                }
                const auto& logical = monitor.logical;
                if (logical.width > 0 && logical.height > 0 && (!mappingId || monitor.mappingId.empty()) &&
                    ei_device_get_region_at(device, logical.x + logical.width / 2.0,
                        logical.y + logical.height / 2.0) == region) {
                    matchedDevice = device;
                    matchedRegion = region;
                }
            }
        }
        if (matchedRegion) {
            AbsoluteMove(matchedDevice, matchedRegion, x, y);
        } else if (singleMonitor) {
            auto* device = Device(EI_DEVICE_CAP_POINTER_ABSOLUTE);
            if (device && !ei_device_get_region(device, 1)) {
                if (auto* region = ei_device_get_region(device, 0)) AbsoluteMove(device, region, x, y);
            }
        }
    }

    void Key(uint16_t vk, uint16_t scan, bool down, bool extended) {
        if (vk >= keys_.size()) return;
        std::lock_guard lock(mutex_);
        Dispatch();
        if (down == (keys_[vk] != 0)) return;
        auto* device = Device(EI_DEVICE_CAP_KEYBOARD);
        if (!device) return;
        const auto code = down ? EvdevKey(vk, scan, extended) : keys_[vk];
        if (!code) return;
        ei_device_keyboard_key(device, code, down);
        Frame(device);
        keys_[vk] = down ? code : 0;
    }

    /// Types a whole UTF-8 string. Characters that have a keycode on the
    /// current layout are typed one by one; the rest (CJK, full-width
    /// punctuation) is pasted through the clipboard because a US layout has no
    /// key for them.
    void Text(const std::string& utf8) {
        std::vector<uint32_t> codePoints;
        if (!DecodeUtf8(utf8, codePoints)) return;
        {
            std::string shown;
            for (uint32_t cp : codePoints) {
                if (cp < 0x80) shown += static_cast<char>(cp);
                else {
                    char buffer[16];
                    const int n = ::snprintf(buffer, sizeof(buffer), "<U+%04X>", cp);
                    if (n > 0) shown.append(buffer, static_cast<size_t>(n));
                }
            }
            g_message("Osmium text: %s", shown.c_str());
        }
        bool allMapped = true;
        for (uint32_t codePoint : codePoints) {
            bool shift = false;
            const uint32_t code = codePoint < 0x80 ? AsciiEvdevKey(codePoint, shift)
                                                  : KeycodeFor(codePoint, shift);
            if (!code) { allMapped = false; break; }
        }
        if (!allMapped) {
            // Paste the whole block through the clipboard instead.
            if (!PasteViaClipboard(utf8)) return;
            Combo(KEY_LEFTCTRL, KEY_V);
            return;
        }
        for (uint32_t codePoint : codePoints) {
            bool shift = false;
            uint32_t code = 0;
            if (codePoint < 0x80) {
                code = AsciiEvdevKey(codePoint, shift);
            } else {
                code = KeycodeFor(codePoint, shift);
                if (!code) continue;
                code += 8;  // xkb keycodes are evdev codes plus 8.
            }
            if (!code) continue;
            {
                std::lock_guard lock(mutex_);
                Dispatch();
                auto* device = Device(EI_DEVICE_CAP_KEYBOARD);
                if (!device) return;
                if (shift) {
                    ei_device_keyboard_key(device, KEY_LEFTSHIFT, true);
                    Frame(device);
                }
                ei_device_keyboard_key(device, code, true);
                ei_device_keyboard_key(device, code, false);
                Frame(device);
                if (shift) {
                    ei_device_keyboard_key(device, KEY_LEFTSHIFT, false);
                    Frame(device);
                }
            }
        }
    }

    /// Presses a modifier plus a letter together (for Ctrl+V).
    void Combo(uint32_t modifier, uint32_t letter) {
        std::lock_guard lock(mutex_);
        Dispatch();
        auto* device = Device(EI_DEVICE_CAP_KEYBOARD);
        if (!device) return;
        ei_device_keyboard_key(device, modifier, true);
        Frame(device);
        ei_device_keyboard_key(device, letter, true);
        ei_device_keyboard_key(device, letter, false);
        ei_device_keyboard_key(device, modifier, false);
        Frame(device);
    }

    void Button(unsigned index, bool down) {
        if (index >= buttons_.size()) return;
        std::lock_guard lock(mutex_);
        Dispatch();
        if (buttons_[index] == down) return;
        if (auto* device = Device(EI_DEVICE_CAP_BUTTON)) {
            ei_device_button_button(device, kButtons[index], down);
            Frame(device);
            buttons_[index] = down;
        }
    }

    void Scroll(int x, int y) {
        std::lock_guard lock(mutex_);
        Dispatch();
        if (auto* device = Device(EI_DEVICE_CAP_SCROLL)) {
            ei_device_scroll_discrete(device, std::clamp(x, -1200, 1200), -std::clamp(y, -1200, 1200));
            Frame(device);
        }
    }

    void SyncInput(const uint8_t (&keys)[32], uint8_t buttons) {
        std::lock_guard lock(mutex_);
        Dispatch();
        auto* keyboard = Device(EI_DEVICE_CAP_KEYBOARD);
        auto* pointer = Device(EI_DEVICE_CAP_BUTTON);
        bool releasedKey = false;
        bool releasedButton = false;
        for (size_t i = 0; i < keys_.size(); ++i) {
            if (!keys_[i] || (keys[i / 8] & (1u << (i % 8)))) continue;
            if (keyboard) ei_device_keyboard_key(keyboard, keys_[i], false);
            keys_[i] = 0;
            releasedKey = true;
        }
        for (size_t i = 0; i < buttons_.size(); ++i) {
            if (!buttons_[i] || (buttons & (1u << i))) continue;
            if (pointer) ei_device_button_button(pointer, kButtons[i], false);
            buttons_[i] = false;
            releasedButton = true;
        }
        if (releasedKey && keyboard) Frame(keyboard);
        if (releasedButton && pointer && (!releasedKey || pointer != keyboard)) Frame(pointer);
    }

private:
    void Dispatch() {
        ei_dispatch(context_);
        while (auto* event = ei_get_event(context_)) {
            const auto type = ei_event_get_type(event);
            if (type == EI_EVENT_SEAT_ADDED) {
                ei_seat_bind_capabilities(ei_event_get_seat(event), EI_DEVICE_CAP_POINTER,
                    EI_DEVICE_CAP_POINTER_ABSOLUTE, EI_DEVICE_CAP_BUTTON, EI_DEVICE_CAP_SCROLL,
                    EI_DEVICE_CAP_KEYBOARD, nullptr);
            } else if (type == EI_EVENT_DEVICE_RESUMED) {
                auto* device = ei_event_get_device(event);
                devices_.push_back(ei_device_ref(device));
                ei_device_start_emulating(device, ++emulationSequence_);
            } else if (type == EI_EVENT_DEVICE_PAUSED || type == EI_EVENT_DEVICE_REMOVED) {
                auto* device = ei_event_get_device(event);
                if (std::erase(devices_, device)) {
                    if (ei_device_has_capability(device, EI_DEVICE_CAP_KEYBOARD)) keys_.fill(0);
                    if (ei_device_has_capability(device, EI_DEVICE_CAP_BUTTON)) buttons_.fill(false);
                    ei_device_unref(device);
                }
            } else if (type == EI_EVENT_DISCONNECT) {
                disconnected_.store(true);
            }
            ei_event_unref(event);
        }
    }

    ei_device* Device(ei_device_capability capability) const {
        if (disconnected_) return nullptr;
        const auto found = std::find_if(devices_.begin(), devices_.end(), [capability](auto* device) {
            return ei_device_has_capability(device, capability);
        });
        return found == devices_.end() ? nullptr : *found;
    }

    void AbsoluteMove(ei_device* device, ei_region* region, double x, double y) {
        const auto width = ei_region_get_width(region);
        const auto height = ei_region_get_height(region);
        if (!width || !height) return;
        ei_device_pointer_motion_absolute(device,
            ei_region_get_x(region) + std::clamp(x, 0.0, 1.0) * (width - 1),
            ei_region_get_y(region) + std::clamp(y, 0.0, 1.0) * (height - 1));
        Frame(device);
    }

    void Frame(ei_device* device) { ei_device_frame(device, ei_now(context_)); }

    /// Maps a Unicode code point to the evdev key code that produces it on the
    /// current layout, and reports whether that key needs Shift.
    ///
    /// A session that connects over EIS may not use the portal's
    /// NotifyKeyboard methods, so the keymap is the only way to type
    /// characters that have no keycode on the current layout.
    uint32_t KeycodeFor(uint32_t codePoint, bool& shift) {
        shift = false;
#ifdef OSMIUM_XKBCOMMON
        if (!keymap_) {
            auto* device = Device(EI_DEVICE_CAP_KEYBOARD);
            if (!device) return 0;
            ei_keymap* map = ei_device_keyboard_get_keymap(device);
            if (!map) return 0;
            const int fd = ei_keymap_get_fd(map);
            if (fd < 0) return 0;
            // The keymap is handed over as an xkb text file; read it fully.
            std::string text;
            char buffer[4096];
            ssize_t got = 0;
            while ((got = ::read(fd, buffer, sizeof(buffer))) > 0)
                text.append(buffer, static_cast<size_t>(got));
            if (text.empty()) return 0;
            xkb_context* context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
            if (!context) return 0;
            xkb_keymap* parsed = xkb_keymap_new_from_string(context, text.c_str(),
                XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
            if (!parsed) {
                xkb_context_unref(context);
                return 0;
            }
            keymap_ = parsed;
            xkb_context_ = context;
        }
        if (!keymap_) return 0;
        for (xkb_keycode_t kc = xkb_keymap_min_keycode(keymap_);
             kc <= xkb_keymap_max_keycode(keymap_); ++kc) {
            for (int level = 0; level < 4; ++level) {
                const xkb_keysym_t* syms = nullptr;
                const int count = xkb_keymap_key_get_syms_by_level(keymap_, kc, 0, level, &syms);
                for (int i = 0; i < count; ++i) {
                    if (syms[i] != static_cast<xkb_keysym_t>(codePoint)) continue;
                    shift = level > 0;
                    return kc;
                }
            }
        }
        return 0;
#else
        (void)codePoint;
        return 0;
#endif
    }

    ei* context_ = nullptr;
    std::mutex mutex_;
    std::atomic<bool> disconnected_{false};
    std::vector<ei_device*> devices_;
#ifdef OSMIUM_XKBCOMMON
    xkb_keymap* keymap_ = nullptr;
    xkb_context* xkb_context_ = nullptr;
#endif
    std::array<uint32_t, 256> keys_{};
    std::array<bool, kButtons.size()> buttons_{};
    uint32_t emulationSequence_ = 0;
};

void ClosePortalObject(GDBusConnection* bus, const char* interface, const char* path) {
    g_dbus_connection_call(bus, kPortal, path, interface, "Close", nullptr, nullptr,
        G_DBUS_CALL_FLAGS_NONE, 4000, nullptr, nullptr, nullptr);
}

struct PortalGrant {
    PortalGrant(GDBusConnection* connection, const char* path)
        : bus(G_DBUS_CONNECTION(g_object_ref(connection))), session(path) {}
    ~PortalGrant() {
        if (closedSignal) g_dbus_connection_signal_unsubscribe(bus, closedSignal);
        Close();
        g_object_unref(bus);
    }
    void Close() {
        if (active.exchange(false)) ClosePortalObject(bus, kPortalSession, session.c_str());
    }
    int OpenFd(const char* interface, const char* method, GCancellable* cancellable = nullptr) const {
        if (!active.load()) return -1;
        g_autoptr(GError) error = nullptr;
        g_autoptr(GUnixFDList) fds = nullptr;
        g_autoptr(GVariant) response = g_dbus_connection_call_with_unix_fd_list_sync(bus, kPortal,
            kPortalPath, interface, method, g_variant_new("(o@a{sv})", session.c_str(),
                g_variant_new_array(G_VARIANT_TYPE("{sv}"), nullptr, 0)),
            G_VARIANT_TYPE("(h)"), G_DBUS_CALL_FLAGS_NONE, 5000, nullptr, &fds, cancellable, &error);
        if (!response || !fds) {
            if (error) g_warning("Osmium Wayland %s: %s", method, error->message);
            return -1;
        }
        int index;
        g_variant_get(response, "(h)", &index);
        return g_unix_fd_list_get(fds, index, nullptr);
    }
    /// Types a Unicode code point through the portal's keysym channel. Unlike
    /// the EIS keycode path this can express any character, so CJK text works.
    bool NotifyKeysym(uint32_t codePoint) const {
        if (!active.load()) return false;
        const auto notify = [&](guint32 state) {
            g_autoptr(GError) error = nullptr;
            g_autoptr(GVariant) reply = g_dbus_connection_call_sync(bus, kPortal, kPortalPath,
                kRemoteDesktop, "NotifyKeyboardKeysym",
                g_variant_new("(oa{sv}iu)", session.c_str(),
                    g_variant_new_array(G_VARIANT_TYPE("{sv}"), nullptr, 0),
                    static_cast<gint32>(codePoint), state),
                G_VARIANT_TYPE("()"), G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, &error);
            if (!reply && error)
                g_warning("Osmium Wayland NotifyKeyboardKeysym: %s", error->message);
            return reply != nullptr;
        };
        // The portal expects a press followed by a release for one character.
        if (!notify(1)) return false;
        return notify(0);
    }
    GDBusConnection* const bus;
    const std::string session;
    guint closedSignal = 0;
    std::vector<PortalMonitor> monitors;
    std::unique_ptr<EisInput> input;
    std::atomic<bool> active{true};
    std::atomic<bool> inUse{false};
};

std::mutex grantMutex;
std::shared_ptr<PortalGrant> grant;
// Request creation, cancellation, and callbacks take place on the GTK main context.
GCancellable* pendingRequest = nullptr;

std::shared_ptr<PortalGrant> GetGrant() {
    std::lock_guard lock(grantMutex);
    return grant;
}

void PortalClosed(GDBusConnection*, const gchar*, const gchar* path,
                  const gchar*, const gchar*, GVariant*, gpointer) {
    const auto current = GetGrant();
    if (current && current->session == path) current->active.store(false);
}

std::vector<PortalMonitor> ReadMonitors(GVariant* response) {
    std::vector<PortalMonitor> result;
    g_autoptr(GVariant) streams = g_variant_lookup_value(response, "streams", G_VARIANT_TYPE("a(ua{sv})"));
    if (!streams) return result;
    GVariantIter iter;
    g_variant_iter_init(&iter, streams);
    guint32 id;
    GVariant* entry;
    while (g_variant_iter_next(&iter, "(u@a{sv})", &id, &entry)) {
        g_autoptr(GVariant) properties = entry;
        PortalMonitor monitor{};
        auto& display = monitor.logical;
        display.name = "Display " + std::to_string(result.size() + 1);
        display.primary = result.empty();
        display.node = id;
        g_variant_lookup(properties, "position", "(ii)", &display.x, &display.y);
        if (!g_variant_lookup(properties, "logical_size", "(ii)", &display.width, &display.height))
            g_variant_lookup(properties, "size", "(ii)", &display.width, &display.height);
        const char* mapping;
        if (g_variant_lookup(properties, "mapping_id", "&s", &mapping)) monitor.mappingId = mapping;
        result.push_back(std::move(monitor));
    }
    return result;
}

struct RequestResult {
    guint32 code = 2;
    GVariant* values = nullptr;
    ~RequestResult() { if (values) g_variant_unref(values); }
    const char* Error() const { return code == 1 ? "wayland_cancelled" : "wayland_error"; }
};

bool PortalRequest(GDBusConnection* bus, const char* interface, const char* method,
                   const char* session, GVariantBuilder& options, GCancellable* cancellable,
                   RequestResult& result) {
    g_autofree char* token = g_uuid_string_random();
    g_strdelimit(token, "-", '_');
    g_autofree char* sender = g_strdup(g_dbus_connection_get_unique_name(bus) + 1);
    g_strdelimit(sender, ".", '_');
    const std::string request = std::string(kPortalPath) + "/request/" + sender + "/" + token;
    g_variant_builder_add(&options, "{sv}", "handle_token", g_variant_new_string(token));
    GVariant* arguments = nullptr;
    if (!session) arguments = g_variant_new("(a{sv})", &options);
    else if (std::string_view(method) == "Start") arguments = g_variant_new("(osa{sv})", session, "", &options);
    else arguments = g_variant_new("(oa{sv})", session, &options);
    auto* context = g_main_context_get_thread_default();
    const guint signal = g_dbus_connection_signal_subscribe(bus, kPortal, "org.freedesktop.portal.Request",
        "Response", request.c_str(), nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
        [](GDBusConnection*, const gchar*, const gchar*, const gchar*, const gchar*,
           GVariant* values, gpointer data) {
            auto& result = *static_cast<RequestResult*>(data);
            if (!result.values) g_variant_get(values, "(u@a{sv})", &result.code, &result.values);
        }, &result, nullptr);
    g_autoptr(GError) error = nullptr;
    g_autoptr(GVariant) reply = g_dbus_connection_call_sync(bus, kPortal, kPortalPath, interface,
        method, arguments, G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 5000, cancellable, &error);
    if (reply) {
        const char* handle;
        g_variant_get(reply, "(&o)", &handle);
        if (request == handle) {
            GSource* source = g_cancellable_source_new(cancellable);
            g_source_set_callback(source, G_SOURCE_FUNC(+[](GCancellable*, gpointer) -> gboolean {
                return G_SOURCE_REMOVE;
            }), nullptr, nullptr);
            g_source_attach(source, context);
            while (!result.values && !g_cancellable_is_cancelled(cancellable))
                g_main_context_iteration(context, true);
            g_source_destroy(source);
            g_source_unref(source);
        }
    } else if (!g_cancellable_is_cancelled(cancellable)) {
        g_warning("Osmium Wayland %s: %s", method, error->message);
    }
    g_dbus_connection_signal_unsubscribe(bus, signal);
    if (g_cancellable_is_cancelled(cancellable)) {
        ClosePortalObject(bus, "org.freedesktop.portal.Request", request.c_str());
        result.code = 1;
    }
    return result.values && result.code == 0;
}

struct PermissionRequest {
    bool input;
    std::function<void(const char*)> reply;
    const char* result = "wayland_error";
    std::shared_ptr<PortalGrant> granted;
};

void Authorize(PermissionRequest& request, GCancellable* cancellable) {
    g_autoptr(GError) error = nullptr;
    g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, cancellable, &error);
    if (!bus) return;
    const char* interface = request.input ? kRemoteDesktop : kScreenCast;
    g_autofree char* sessionToken = g_uuid_string_random();
    g_strdelimit(sessionToken, "-", '_');
    GVariantBuilder options;
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    g_variant_builder_add(&options, "{sv}", "session_handle_token", g_variant_new_string(sessionToken));
    RequestResult created;
    if (!PortalRequest(bus, interface, "CreateSession", nullptr, options, cancellable, created)) {
        request.result = created.Error();
        return;
    }
    const char* session;
    if (!g_variant_lookup(created.values, "session_handle", "&s", &session) &&
        !g_variant_lookup(created.values, "session_handle", "&o", &session)) return;
    auto current = std::make_shared<PortalGrant>(bus, session);
    g_autofree char* path = g_build_filename(g_get_user_config_dir(), "com.osmium.desktop",
        request.input ? "wayland-control-token" : "wayland-view-token", nullptr);
    g_autofree char* token = nullptr;
    g_file_get_contents(path, &token, nullptr, nullptr);
    const auto addPersistence = [&] {
        g_variant_builder_add(&options, "{sv}", "persist_mode", g_variant_new_uint32(2));
        if (token && *token) g_variant_builder_add(&options, "{sv}", "restore_token", g_variant_new_string(token));
    };
    if (request.input) {
        g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
        g_variant_builder_add(&options, "{sv}", "types", g_variant_new_uint32(kPointerAndKeyboard));
        addPersistence();
        RequestResult selected;
        if (!PortalRequest(bus, interface, "SelectDevices", session, options, cancellable, selected)) {
            request.result = selected.Error();
            return;
        }
    }
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    g_variant_builder_add(&options, "{sv}", "types", g_variant_new_uint32(1));
    g_variant_builder_add(&options, "{sv}", "multiple", g_variant_new_boolean(true));
    g_variant_builder_add(&options, "{sv}", "cursor_mode", g_variant_new_uint32(4));
    // Combined sessions negotiate persistence on SelectDevices only.
    if (!request.input) addPersistence();
    RequestResult selected;
    if (!PortalRequest(bus, kScreenCast, "SelectSources", session, options, cancellable, selected)) {
        request.result = selected.Error();
        return;
    }
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    RequestResult started;
    if (!PortalRequest(bus, interface, "Start", session, options, cancellable, started)) {
        request.result = started.Error();
        return;
    }
    current->monitors = ReadMonitors(started.values);
    if (current->monitors.empty()) {
        request.result = "wayland_screen";
        return;
    }
    if (request.input) {
        guint32 devices = 0;
        g_variant_lookup(started.values, "devices", "u", &devices);
        current->input = std::make_unique<EisInput>();
        if ((devices & kPointerAndKeyboard) != kPointerAndKeyboard ||
            !current->input->Open(current->OpenFd(kRemoteDesktop, "ConnectToEIS", cancellable))) {
            request.result = "wayland_input";
            return;
        }
    }
    const char* restore;
    if (g_variant_lookup(started.values, "restore_token", "&s", &restore) && *restore) {
        g_autofree char* directory = g_path_get_dirname(path);
        if (g_mkdir_with_parents(directory, 0700) == 0)
            g_file_set_contents_full(path, restore, -1, G_FILE_SET_CONTENTS_CONSISTENT, 0600, nullptr);
    }
    request.result = "ready";
    request.granted = std::move(current);
}

void AuthorizeThread(GTask* task, gpointer, gpointer data, GCancellable* cancellable) {
    auto& request = *static_cast<PermissionRequest*>(data);
    GMainContext* context = g_main_context_new();
    g_main_context_push_thread_default(context);
    Authorize(request, cancellable);
    g_main_context_pop_thread_default(context);
    g_main_context_unref(context);
    g_task_return_boolean(task, TRUE);
}

void Authorized(GObject*, GAsyncResult* result, gpointer) {
    auto* task = G_TASK(result);
    auto& request = *static_cast<PermissionRequest*>(g_task_get_task_data(task));
    const bool current = pendingRequest == g_task_get_cancellable(task);
    if (current) pendingRequest = nullptr;
    if (!g_task_propagate_boolean(task, nullptr) || !current) {
        request.reply("wayland_cancelled");
    } else {
        if (request.granted) {
            request.granted->closedSignal = g_dbus_connection_signal_subscribe(request.granted->bus,
                kPortal, kPortalSession, "Closed", request.granted->session.c_str(), nullptr,
                G_DBUS_SIGNAL_FLAGS_NONE, PortalClosed, nullptr, nullptr);
            std::lock_guard lock(grantMutex);
            grant = std::move(request.granted);
        }
        request.reply(request.result);
    }
}

class WaylandHostDesktop final : public HostDesktop {
public:
    WaylandHostDesktop(std::shared_ptr<PortalGrant> grant, bool input)
        : grant_(std::move(grant)), input_(input ? grant_->input.get() : nullptr) {}
    ~WaylandHostDesktop() override {
        ReleaseInput();
        grant_->inUse.store(false);
    }
    bool Open() {
        return (!input_ || input_->WaitForDevices()) &&
               Available() && capture_.Open(grant_->OpenFd(kScreenCast, "OpenPipeWireRemote"), grant_->monitors) &&
               Available();
    }
    bool Available() const override { return grant_->active.load() && (!input_ || input_->Connected()); }
    std::vector<DisplayInfo> Displays() override { return capture_.Displays(); }
    bool Capture(const DisplayInfo& display, bool cursor, DesktopFrame& frame) override {
        return Available() && capture_.Capture(display, cursor, frame);
    }
    void Move(const DisplayInfo& display, bool absolute, double x, double y) override {
        if (!input_ || !Available()) return;
        const auto it = std::find_if(grant_->monitors.begin(), grant_->monitors.end(), [&](const auto& monitor) {
            return monitor.logical.node == display.node;
        });
        if (it != grant_->monitors.end()) input_->Move(*it, absolute, x, y, grant_->monitors.size() == 1);
    }
    void Key(uint16_t vk, uint16_t scan, bool down, bool extended) override {
        if (input_ && Available()) input_->Key(vk, scan, down, extended);
    }
    void Text(const std::string& utf8) override {
        if (utf8.empty() || !input_ || !Available()) return;
        input_->Text(utf8);
    }
    void Button(unsigned index, bool down) override {
        if (input_ && Available()) input_->Button(index, down);
    }
    void Scroll(int x, int y) override {
        if (input_ && Available()) input_->Scroll(x, y);
    }
    void SyncInput(const uint8_t (&keys)[32], uint8_t buttons) override {
        if (input_ && Available()) input_->SyncInput(keys, buttons);
    }
    void ReleaseInput() override {
        const uint8_t keys[32]{};
        if (input_) input_->SyncInput(keys, 0);
    }

private:
    std::shared_ptr<PortalGrant> grant_;
    EisInput* const input_;
    WaylandCapture capture_;
};
} // namespace

int WaylandPermissions() {
    const auto current = GetGrant();
    if (!current || !current->active.load()) return 0;
    return 1 | (current->input && current->input->Connected() ? 2 : 0);
}

std::vector<DisplayInfo> WaylandDisplays() {
    const auto current = GetGrant();
    std::vector<DisplayInfo> displays;
    if (current && current->active.load()) {
        for (const auto& monitor : current->monitors) displays.push_back(monitor.logical);
    }
    return displays;
}

void ReleaseWaylandPermissions() {
    if (auto* pending = std::exchange(pendingRequest, nullptr)) g_cancellable_cancel(pending);
    std::shared_ptr<PortalGrant> previous;
    {
        std::lock_guard lock(grantMutex);
        previous = std::move(grant);
    }
    if (previous) previous->Close();
}

/// Restores a previously granted portal permission without showing any UI.
/// Returns "ready" when the stored restore token is still valid, "unsupported"
/// when there is nothing to restore or the token expired.
std::string RestoreWaylandPermissions(bool input) {
    g_autofree char* path = g_build_filename(g_get_user_config_dir(), "com.osmium.desktop",
        input ? "wayland-control-token" : "wayland-view-token", nullptr);
    g_autofree char* token = nullptr;
    if (!g_file_get_contents(path, &token, nullptr, nullptr) || !token || !*token) return "unsupported";

    g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
    if (!bus) return "unsupported";
    g_autoptr(GCancellable) cancellable = g_cancellable_new();
    const char* interface = input ? kRemoteDesktop : kScreenCast;

    // A restore session reuses the stored token; the portal answers without
    // prompting the user when the grant is still valid.
    g_autofree char* sessionToken = g_uuid_string_random();
    g_strdelimit(sessionToken, "-", '_');
    GVariantBuilder options;
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    g_variant_builder_add(&options, "{sv}", "session_handle_token", g_variant_new_string(sessionToken));
    g_variant_builder_add(&options, "{sv}", "persist_mode", g_variant_new_uint32(2));
    g_variant_builder_add(&options, "{sv}", "restore_token", g_variant_new_string(token));

    RequestResult created;
    if (!PortalRequest(bus, interface, "CreateSession", nullptr, options, cancellable, created))
        return "unsupported";
    const char* session;
    if (!g_variant_lookup(created.values, "session_handle", "&s", &session) &&
        !g_variant_lookup(created.values, "session_handle", "&o", &session)) return "unsupported";
    auto current = std::make_shared<PortalGrant>(bus, session);

    if (input) {
        g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
        g_variant_builder_add(&options, "{sv}", "types", g_variant_new_uint32(kPointerAndKeyboard));
        g_variant_builder_add(&options, "{sv}", "persist_mode", g_variant_new_uint32(2));
        g_variant_builder_add(&options, "{sv}", "restore_token", g_variant_new_string(token));
        RequestResult selected;
        if (!PortalRequest(bus, interface, "SelectDevices", session, options, cancellable, selected))
            return "unsupported";
    }
    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    g_variant_builder_add(&options, "{sv}", "types", g_variant_new_uint32(1));
    g_variant_builder_add(&options, "{sv}", "multiple", g_variant_new_boolean(true));
    g_variant_builder_add(&options, "{sv}", "cursor_mode", g_variant_new_uint32(4));
    RequestResult selected;
    if (!PortalRequest(bus, kScreenCast, "SelectSources", session, options, cancellable, selected))
        return "unsupported";

    g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
    RequestResult started;
    if (!PortalRequest(bus, interface, "Start", session, options, cancellable, started))
        return "unsupported";
    current->monitors = ReadMonitors(started.values);
    if (current->monitors.empty()) return "unsupported";
    if (input) {
        guint32 devices = 0;
        g_variant_lookup(started.values, "devices", "u", &devices);
        current->input = std::make_unique<EisInput>();
        if ((devices & kPointerAndKeyboard) != kPointerAndKeyboard ||
            !current->input->Open(current->OpenFd(kRemoteDesktop, "ConnectToEIS", cancellable)))
            return "unsupported";
    }
    {
        std::lock_guard lock(grantMutex);
        grant = std::move(current);
    }
    return "ready";
}

void RequestWaylandPermissions(bool input, std::function<void(const char*)> reply) {
    const auto permissions = WaylandPermissions();
    if ((permissions & 1) && (!input || (permissions & 2))) {
        reply("ready");
        return;
    }
    ReleaseWaylandPermissions();
    g_autoptr(GCancellable) cancellable = g_cancellable_new();
    pendingRequest = cancellable;
    g_autoptr(GTask) task = g_task_new(nullptr, cancellable, Authorized, nullptr);
    g_task_set_task_data(task, new PermissionRequest{input, std::move(reply)},
        [](gpointer data) { delete static_cast<PermissionRequest*>(data); });
    g_task_run_in_thread(task, AuthorizeThread);
}

std::unique_ptr<HostDesktop> OpenWaylandHostDesktop(bool input) {
    auto current = GetGrant();
    if (!current || !current->active.load() || (input && !current->input) || current->inUse.exchange(true))
        return nullptr;
    auto desktop = std::make_unique<WaylandHostDesktop>(std::move(current), input);
    if (!desktop->Open()) return nullptr;
    return desktop;
}

} // namespace osmium::linux_desktop
