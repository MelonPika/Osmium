#include "LinuxFrameSink.h"
#include "OsmiumMobileApi.h"

#include <X11/Xlib.h>
#include <X11/keysym.h>

#include <array>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <memory>
#include <thread>

extern "C" {
int32_t OsmiumLinux_StartHostConfigured(void*, const uint8_t*, int32_t, int32_t,
    void**, const int32_t*, const char*);
void OsmiumLinux_StopHost(void*);
}

using namespace std::chrono_literals;
using namespace osmium::mobile;

namespace {
using Transport = std::unique_ptr<void, decltype(&OsmiumMobile_DestroyTransport)>;
constexpr std::array<uint8_t, 16> token{1};
constexpr std::array<uint8_t, 32> key{2};
constexpr std::array<uint8_t, 32> tag{3};

Transport OpenTransport(bool host) {
    void* handle = nullptr;
    char candidates[64]{};
    if (!OsmiumMobile_CreateTransport(nullptr, 0, &handle, candidates, sizeof(candidates)))
        return {nullptr, OsmiumMobile_DestroyTransport};
    Transport transport(handle, OsmiumMobile_DestroyTransport);
    if (host) OsmiumMobile_SetTransportHostRole(handle);
    if (!OsmiumMobile_SetTransportKey(handle, key.data()) ||
        !OsmiumMobile_EnableRelay(handle, token.data(), "test")) transport.reset();
    return transport;
}

void Forward(void* from, void* to) {
    std::array<uint8_t, 32768> batch{};
    int droppable = 0;
    for (int i = 0; i < 64; ++i) {
        const int len = OsmiumMobile_PollRelayOutgoing(from, batch.data() + 2, batch.size() - 2, &droppable);
        if (len <= 0) break;
        batch[0] = static_cast<uint8_t>(len);
        batch[1] = static_cast<uint8_t>(len >> 8);
        OsmiumMobile_PushRelayBatch(to, batch.data(), len + 2);
    }
}

bool WaitFor(const auto& condition) {
    const auto expires = std::chrono::steady_clock::now() + 5s;
    do {
        if (condition()) return true;
        std::this_thread::sleep_for(10ms);
    } while (std::chrono::steady_clock::now() < expires);
    return false;
}

bool Check(bool ok, const char* description) {
    std::fprintf(ok ? stdout : stderr, "%s %s\n", ok ? "PASS" : "FAIL", description);
    return ok;
}

bool KeyIsDown(Display* display) {
    char keys[32]{};
    XQueryKeymap(display, keys);
    const auto code = XKeysymToKeycode(display, XK_a);
    return (keys[code / 8] & (1 << (code % 8))) != 0;
}

bool RunSession(Display* display, bool viewOnly, bool validCode, int codec) {
    const auto server = OpenTransport(true);
    const auto client = OpenTransport(false);
    if (!Check(server && client, "relay transports")) return false;
    std::jthread bridge([&](std::stop_token stopped) {
        while (!stopped.stop_requested()) {
            Forward(server.get(), client.get());
            Forward(client.get(), server.get());
            std::this_thread::sleep_for(1ms);
        }
    });
    const int32_t limits[8] = {};
    void* hostPtr = nullptr;
    int32_t started = 0;
    std::thread accept([&] {
        started = OsmiumLinux_StartHostConfigured(server.get(), tag.data(),
            4 | (viewOnly ? 1 : 0), 10000, &hostPtr, limits, nullptr);
    });
    OsmiumMobileClientConfig config{};
    config.desiredWidth = 640;
    config.desiredHeight = 480;
    config.desiredFps = 30;
    config.desiredBitrateKbps = 1000;
    config.codecPreference = codec;
    const std::array<uint8_t, 32> wrongTag{4};
    char error[128]{};
    const int32_t authenticated = OsmiumMobile_AuthenticateClient(client.get(),
        validCode ? tag.data() : wrongTag.data(), &config, 10000, error, sizeof(error));
    accept.join();
    std::unique_ptr<void, decltype(&OsmiumLinux_StopHost)> host(hostPtr, OsmiumLinux_StopHost);
    if (!validCode) return Check(authenticated != 1 && started == -1 && !host, "incorrect access code rejected");
    if (!Check(authenticated == 1 && started == 1 && host, "authenticated Linux host")) {
        std::fprintf(stderr, "Client result=%d host result=%d error=%s\n", authenticated, started, error);
        return false;
    }

    std::atomic<int> rendered{0};
    const auto sink = RegisterLinuxFrameSink([](void* data) {
        static_cast<std::atomic<int>*>(data)->fetch_add(1);
    }, &rendered);
    void* sessionPtr = nullptr;
    const auto startResult = OsmiumMobile_StartSession(client.get(), sink, &config, &sessionPtr);
    std::unique_ptr<void, decltype(&OsmiumMobile_StopSession)> session(sessionPtr, OsmiumMobile_StopSession);
    const bool gotFrame = startResult == 1 && WaitFor([&] { return rendered.load() > 0; });
    const auto frame = CopyLinuxPixelFrame(sink);
    UnregisterLinuxFrameSink(sink);
    if (!Check(gotFrame && frame && frame->width == 640 && frame->height == 480,
            "captured X11 screen and decoded RGBA frame")) return false;
    const auto offset = (frame->height / 4 * frame->width + frame->width / 4) * 4;
    if (!Check(frame->rgba[offset] > 140 && frame->rgba[offset + 1] < 100 &&
               frame->rgba[offset + 2] < 100, "captured screen color")) return false;

    OsmiumMobileStats stats{};
    OsmiumMobile_GetStats(session.get(), &stats);
    if (!Check(stats.codecId == static_cast<uint32_t>(codec), "requested encoder and decoder negotiated")) return false;

    auto root = DefaultRootWindow(display);
    XWarpPointer(display, None, root, 0, 0, 0, 0, 1, 1);
    XSync(display, False);
    OsmiumMobile_SendMouseMove(session.get(), 1, 0.75f, 0.75f);
    OsmiumMobile_SendKey(session.get(), 'A', 0x1e, 1, 0);
    const auto moved = [&] {
        Window rr{}, child{};
        int x{}, y{}, localX{}, localY{};
        unsigned mask{};
        XQueryPointer(display, root, &rr, &child, &x, &y, &localX, &localY, &mask);
        return x > 100 && y > 100;
    };
    bool inputPassed;
    if (viewOnly) {
        std::this_thread::sleep_for(300ms);
        inputPassed = Check(!moved() && !KeyIsDown(display), "view-only session leaves local input alone");
    } else {
        inputPassed = Check(WaitFor([&] { return moved() && KeyIsDown(display); }), "remote X11 keyboard and mouse");
    }
    host.reset();
    return Check(!KeyIsDown(display), "held remote key released at disconnect") && inputPassed;
}
} // namespace

int main() {
    if (!XInitThreads()) return 1;
    std::unique_ptr<Display, decltype(&XCloseDisplay)> display(XOpenDisplay(nullptr), XCloseDisplay);
    if (!Check(display != nullptr, "isolated X11 display")) return 1;
    auto* connection = display.get();
    const auto root = DefaultRootWindow(connection);
    XSetWindowBackground(connection, root, 0xd02010);
    XClearWindow(connection, root);
    XSync(connection, False);
    return RunSession(connection, false, false, 1) &&
           RunSession(connection, false, true, 1) &&
           RunSession(connection, true, true, 2) ? 0 : 1;
}
