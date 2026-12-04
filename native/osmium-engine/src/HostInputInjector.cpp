#include "HostInputInjector.h"
#include "HostSystemAgent.h"
#include "DriverSetupHelper.h"
#include "UsbIpVirtualDevices.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace osmium
{
    HostInputInjector::HostInputInjector(bool allowAgentForwarding)
        : m_AllowAgentForwarding(allowAgentForwarding)
    {
    }

    HostInputInjector::~HostInputInjector()
    {
        {
            std::lock_guard<std::mutex> lock(m_AgentMutex);
            CloseAgentPipeLocked();
        }
        if (m_LastInputDesk)
        {
            CloseDesktop(m_LastInputDesk);
            m_LastInputDesk = nullptr;
        }
    }

    void HostInputInjector::SetTargetDisplayRect(RECT rect)
    {
        {
            std::lock_guard<std::mutex> lock(m_RectMutex);
            m_DisplayRect = rect;
            if (m_Touch) m_Touch->SetTargetDisplayRect(rect);
        }
        m_AgentRectDirty.store(true);
    }

    bool HostInputInjector::WillUseVirtualMouse(const uint8_t* data, size_t len) const
    {
        if (!m_UseVirtualMouse.load() || !m_VirtualDevices || !m_VirtualDevices->HasActiveHidConsumer())
        {
            return false;
        }
        if (!data || len < sizeof(proto::AppPacketHeader))
        {
            return false;
        }

        const auto* hdr = reinterpret_cast<const proto::AppPacketHeader*>(data);
        switch (static_cast<proto::AppPacketType>(hdr->type))
        {
        case proto::AppPacketType::InputMouseMove:
            if (len >= sizeof(proto::InputMouseMovePayload))
            {
                const auto* pkt = reinterpret_cast<const proto::InputMouseMovePayload*>(data);
                return !pkt->isAbsolute;
            }
            return false;
        case proto::AppPacketType::InputMouseButton:
            return len >= sizeof(proto::InputMouseButtonPayload);
        case proto::AppPacketType::InputMouseWheel:
            return len >= sizeof(proto::InputMouseWheelPayload);
        default:
            return false;
        }
    }

    void HostInputInjector::CloseAgentPipeLocked()
    {
        if (m_AgentPipe != INVALID_HANDLE_VALUE)
        {
            CloseHandle(m_AgentPipe);
            m_AgentPipe = INVALID_HANDLE_VALUE;
        }
    }

    bool HostInputInjector::EnsureAgentConnectedLocked()
    {
        if (!m_AllowAgentForwarding)
        {
            return false;
        }

        static const bool s_RunningAsSystem = DriverSetupHelper::IsRunningAsSystem();
        if (s_RunningAsSystem)
        {
            return false;
        }

        if (m_AgentPipe != INVALID_HANDLE_VALUE)
        {
            return true;
        }

        const uint64_t nowMs = NowMillis();
        if (m_LastAgentProbeMs != 0 && (nowMs - m_LastAgentProbeMs) < 1500)
        {
            return false;
        }
        m_LastAgentProbeMs = nowMs;

        DWORD mySid = 0;
        if (!ProcessIdToSessionId(GetCurrentProcessId(), &mySid))
        {
            return false;
        }

        std::wstring pipeName = HostSystemAgent::GetInputAgentPipeName(mySid);
        auto tryOpenPipe = [&]() -> HANDLE
        {
            HANDLE h = CreateFileW(
                pipeName.c_str(),
                GENERIC_READ | GENERIC_WRITE,
                0,
                nullptr,
                OPEN_EXISTING,
                0,
                nullptr);
            if (h == INVALID_HANDLE_VALUE && GetLastError() == ERROR_PIPE_BUSY)
            {
                if (WaitNamedPipeW(pipeName.c_str(), 150))
                {
                    h = CreateFileW(
                        pipeName.c_str(),
                        GENERIC_READ | GENERIC_WRITE,
                        0,
                        nullptr,
                        OPEN_EXISTING,
                        0,
                        nullptr);
                }
            }
            return h;
        };

        HANDLE h = tryOpenPipe();
        if (h == INVALID_HANDLE_VALUE)
        {
            if (HostSystemAgent::RequestServiceEnsureInputAgent(1500))
            {
                h = tryOpenPipe();
            }
        }

        if (h == INVALID_HANDLE_VALUE)
        {
            return false;
        }

        DWORD mode = PIPE_READMODE_MESSAGE;
        SetNamedPipeHandleState(h, &mode, nullptr, nullptr);
        m_AgentPipe = h;
        m_AgentRectDirty.store(true);
        m_LoggedAgentErr = false;
        OSM_LOG_INFO("HostInputInjector connected to SYSTEM input agent (session=%lu)", mySid);
        return true;
    }

    bool HostInputInjector::SendAgentMessageLocked(AgentInputOp op, const void* payload, size_t payloadLen)
    {
        if (m_AgentPipe == INVALID_HANDLE_VALUE || payloadLen > 65536)
        {
            return false;
        }

        const size_t totalLen = sizeof(AgentInputMsgHeader) + payloadLen;
        AgentInputMsgHeader hdr{};
        hdr.magic = kAgentInputMagic;
        hdr.op = static_cast<uint8_t>(op);
        hdr.payloadLen = static_cast<uint32_t>(payloadLen);

        uint8_t stackBuf[512];
        std::vector<uint8_t> heapBuf;
        uint8_t* buf = stackBuf;
        if (totalLen > sizeof(stackBuf))
        {
            heapBuf.resize(totalLen);
            buf = heapBuf.data();
        }

        memcpy(buf, &hdr, sizeof(hdr));
        if (payloadLen > 0 && payload)
        {
            memcpy(buf + sizeof(hdr), payload, payloadLen);
        }

        DWORD written = 0;
        BOOL ok = WriteFile(m_AgentPipe, buf, static_cast<DWORD>(totalLen), &written, nullptr);
        if (!ok || written != static_cast<DWORD>(totalLen))
        {
            DWORD err = GetLastError();
            CloseAgentPipeLocked();
            if (!m_LoggedAgentErr)
            {
                m_LoggedAgentErr = true;
                OSM_LOG_WARN("HostInputInjector write to SYSTEM input agent failed (err=%lu), falling back locally",
                             err);
            }
            const uint64_t nowMs = NowMillis();
            m_LastAgentProbeMs = (nowMs > 1200) ? (nowMs - 1200) : 0;
            return false;
        }
        return true;
    }

    bool HostInputInjector::TryForwardPacketToAgent(const uint8_t* data, size_t len)
    {
        std::lock_guard<std::mutex> lock(m_AgentMutex);
        if (!EnsureAgentConnectedLocked())
        {
            return false;
        }

        if (m_AgentRectDirty.exchange(false))
        {
            RECT rect{};
            {
                std::lock_guard<std::mutex> rlock(m_RectMutex);
                rect = m_DisplayRect;
            }
            if (!SendAgentMessageLocked(AgentInputOp::SetDisplayRect, &rect, sizeof(rect)))
            {
                m_AgentRectDirty.store(true);
                return false;
            }
        }

        if (!SendAgentMessageLocked(AgentInputOp::InjectPacket, data, len)) return false;

        const auto type = static_cast<proto::AppPacketType>(data[0]);
        if (type == proto::AppPacketType::InputMouseButton &&
            len >= sizeof(proto::InputMouseButtonPayload))
        {
            const auto* button = reinterpret_cast<const proto::InputMouseButtonPayload*>(data);
            if (m_SecureMouseButtonsForwarded < 8 && HostSystemAgent::IsInputDesktopSecure())
            {
                ++m_SecureMouseButtonsForwarded;
                OSM_LOG_INFO("Forwarded secure desktop mouse button %u (down=%d, seq=%u) to SYSTEM input agent",
                             button->button, button->isDown != 0, button->hdr.reserved);
            }
        }
        else if (type == proto::AppPacketType::InputTouch && !m_LoggedSecureTouch &&
                 HostSystemAgent::IsInputDesktopSecure())
        {
            m_LoggedSecureTouch = true;
            OSM_LOG_INFO("Forwarded native touch on secure desktop to SYSTEM input agent for mouse fallback");
        }
        return true;
    }

    bool HostInputInjector::TryForwardReleaseAllToAgent()
    {
        std::lock_guard<std::mutex> lock(m_AgentMutex);
        m_SecureMouseButtonsForwarded = 0;
        m_LoggedSecureTouch = false;
        if (!EnsureAgentConnectedLocked())
        {
            return false;
        }
        return SendAgentMessageLocked(AgentInputOp::ReleaseAllInputs, nullptr, 0);
    }

    void HostInputInjector::InjectPacket(const uint8_t* data, size_t len)
    {
        if (!m_Enabled.load() || !data || len < sizeof(proto::AppPacketHeader)) return;

        const auto* hdr = reinterpret_cast<const proto::AppPacketHeader*>(data);
        const auto pktType = static_cast<proto::AppPacketType>(hdr->type);
        const bool isInputPkt =
            pktType == proto::AppPacketType::InputKey ||
            pktType == proto::AppPacketType::InputMouseMove ||
            pktType == proto::AppPacketType::InputMouseButton ||
            pktType == proto::AppPacketType::InputMouseWheel ||
            pktType == proto::AppPacketType::InputUnicodeText ||
            pktType == proto::AppPacketType::InputTouch ||
            pktType == proto::AppPacketType::InputGamepad;

        if (!isInputPkt) return;

        if (pktType == proto::AppPacketType::InputGamepad && len >= sizeof(proto::InputGamepadPayload))
        {
            HandleGamepad(*reinterpret_cast<const proto::InputGamepadPayload*>(data));
            return;
        }

        if (pktType == proto::AppPacketType::InputKey && len >= sizeof(proto::InputKeyPayload))
        {
            InjectKey(*reinterpret_cast<const proto::InputKeyPayload*>(data));
            return;
        }
        if (pktType == proto::AppPacketType::InputMouseButton && len >= sizeof(proto::InputMouseButtonPayload))
        {
            InjectMouseButton(*reinterpret_cast<const proto::InputMouseButtonPayload*>(data));
            return;
        }

        if (m_AllowAgentForwarding && !WillUseVirtualMouse(data, len))
        {
            if (TryForwardPacketToAgent(data, len))
            {
                return;
            }
        }

        switch (pktType)
        {
        case proto::AppPacketType::InputMouseMove:
            if (len >= sizeof(proto::InputMouseMovePayload))
            {
                HandleMouseMove(*reinterpret_cast<const proto::InputMouseMovePayload*>(data));
            }
            break;
        case proto::AppPacketType::InputMouseWheel:
            if (len >= sizeof(proto::InputMouseWheelPayload))
            {
                HandleMouseWheel(*reinterpret_cast<const proto::InputMouseWheelPayload*>(data));
            }
            break;
        case proto::AppPacketType::InputUnicodeText:
            HandleUnicodeText(data, len);
            break;
        case proto::AppPacketType::InputTouch:
            HandleTouch(data, len);
            break;
        default:
            break;
        }
    }

    namespace
    {
        uint8_t HidButtonBit(uint8_t button)
        {
            switch (button)
            {
            case 1: return 0x01;
            case 3: return 0x02;
            case 2: return 0x04;
            case 4: return 0x08;
            case 5: return 0x10;
            default: return 0;
            }
        }
    }

    HeldInputRoute HostInputInjector::RouteMouseButton(const proto::InputMouseButtonPayload& pkt,
                                                       HeldInputRoute forced)
    {
        const uint8_t hidBit = HidButtonBit(pkt.button);
        const bool useHid = (forced == HeldInputRoute::None)
                                ? (m_UseVirtualMouse.load() && m_VirtualDevices &&
                                    m_VirtualDevices->HasActiveHidConsumer())
                                : (forced == HeldInputRoute::VirtualHid);
        if (useHid && hidBit != 0 && m_VirtualDevices)
        {
            m_VirtualDevices->PushMouseButton(hidBit, pkt.isDown != 0);
            return HeldInputRoute::VirtualHid;
        }
        if (forced != HeldInputRoute::Local && m_AllowAgentForwarding &&
            TryForwardPacketToAgent(reinterpret_cast<const uint8_t*>(&pkt), sizeof(pkt)))
        {
            return HeldInputRoute::Agent;
        }
        HandleMouseButtonLocal(pkt);
        return HeldInputRoute::Local;
    }

    HeldInputRoute HostInputInjector::RouteKey(const proto::InputKeyPayload& pkt, HeldInputRoute forced)
    {
        if (forced != HeldInputRoute::Local && m_AllowAgentForwarding &&
            TryForwardPacketToAgent(reinterpret_cast<const uint8_t*>(&pkt), sizeof(pkt)))
        {
            return HeldInputRoute::Agent;
        }
        HandleKey(pkt);
        return HeldInputRoute::Local;
    }

    void HostInputInjector::InjectMouseButton(const proto::InputMouseButtonPayload& pkt)
    {
        const int idx = static_cast<int>(pkt.button) - 1;
        if (idx < 0 || idx >= 8)
        {
            RouteMouseButton(pkt, HeldInputRoute::None);
            return;
        }
        if (pkt.isDown)
        {
            const HeldInputRoute route = RouteMouseButton(pkt, HeldInputRoute::None);
            std::lock_guard<std::mutex> lock(m_HeldMutex);
            m_HeldButtons[idx] = route;
            return;
        }
        HeldInputRoute held = HeldInputRoute::None;
        {
            std::lock_guard<std::mutex> lock(m_HeldMutex);
            held = m_HeldButtons[idx];
            m_HeldButtons[idx] = HeldInputRoute::None;
        }


        if (held == HeldInputRoute::None) return;
        RouteMouseButton(pkt, held);
    }

    void HostInputInjector::InjectKey(const proto::InputKeyPayload& pkt)
    {
        if (pkt.vkCode >= 256)
        {
            RouteKey(pkt, HeldInputRoute::None);
            return;
        }
        if (pkt.isDown)
        {
            const HeldInputRoute route = RouteKey(pkt, HeldInputRoute::None);
            std::lock_guard<std::mutex> lock(m_HeldMutex);
            m_HeldKeys[pkt.vkCode] = {route, pkt.isExtended, pkt.scanCode};
            return;
        }
        HeldInputRoute held = HeldInputRoute::None;
        {
            std::lock_guard<std::mutex> lock(m_HeldMutex);
            held = m_HeldKeys[pkt.vkCode].route;
            m_HeldKeys[pkt.vkCode] = {};
        }
        if (held == HeldInputRoute::None) return;
        RouteKey(pkt, held);
    }

    void HostInputInjector::ReconcileHeldInput(uint8_t heldButtons, const uint8_t* heldKeys32)
    {
        HeldInputRoute buttons[8]{};
        HeldKey keys[256]{};
        bool any = false;
        {
            std::lock_guard<std::mutex> lock(m_HeldMutex);
            for (int i = 0; i < 8; ++i)
            {
                if (m_HeldButtons[i] != HeldInputRoute::None && (heldButtons & (1U << i)) == 0)
                {
                    buttons[i] = m_HeldButtons[i];
                    m_HeldButtons[i] = HeldInputRoute::None;
                    any = true;
                }
            }
            for (int vk = 0; vk < 256; ++vk)
            {
                const bool clientHeld = heldKeys32 && (heldKeys32[vk >> 3] & (1U << (vk & 7))) != 0;
                if (m_HeldKeys[vk].route != HeldInputRoute::None && !clientHeld)
                {
                    keys[vk] = m_HeldKeys[vk];
                    m_HeldKeys[vk] = {};
                    any = true;
                }
            }
        }
        if (!any) return;

        for (int i = 0; i < 8; ++i)
        {
            if (buttons[i] == HeldInputRoute::None) continue;
            proto::InputMouseButtonPayload up{};
            up.hdr.type = static_cast<uint8_t>(proto::AppPacketType::InputMouseButton);
            up.button = static_cast<uint8_t>(i + 1);
            up.isDown = 0;
            RouteMouseButton(up, buttons[i]);
            OSM_LOG_INFO("HostInputInjector released stale mouse button %d (route=%d)", i + 1,
                         static_cast<int>(buttons[i]));
        }
        for (int vk = 0; vk < 256; ++vk)
        {
            if (keys[vk].route == HeldInputRoute::None) continue;
            proto::InputKeyPayload up{};
            up.hdr.type = static_cast<uint8_t>(proto::AppPacketType::InputKey);
            up.vkCode = static_cast<uint16_t>(vk);
            up.scanCode = keys[vk].scanCode;
            up.isExtended = keys[vk].isExtended;
            up.isDown = 0;
            RouteKey(up, keys[vk].route);
            OSM_LOG_INFO("HostInputInjector released stale key vk=0x%02X (route=%d)", vk,
                         static_cast<int>(keys[vk].route));
        }
    }

    void HostInputInjector::ReleaseHeldInput()
    {
        ReconcileHeldInput(0, nullptr);
    }

    bool HostInputInjector::HasHeldInput() const
    {
        std::lock_guard<std::mutex> lock(m_HeldMutex);
        for (const auto route : m_HeldButtons)
        {
            if (route != HeldInputRoute::None) return true;
        }
        for (const auto& key : m_HeldKeys)
        {
            if (key.route != HeldInputRoute::None) return true;
        }
        return false;
    }

    void HostInputInjector::ReleaseAllInputs()
    {
        ReleaseHeldInput();
        m_SecureMouseButtonsLogged = 0;
        m_SecureTouchDown.reset();
        m_LastSecureTouchEdge.reset();
        if (m_VirtualDevices)
        {
            m_VirtualDevices->ResetAllVirtualGamepads();
        }
        {
            std::lock_guard<std::mutex> lock(m_RectMutex);
            if (m_Touch) m_Touch->ReleaseAll();
        }

        if (m_AllowAgentForwarding && TryForwardReleaseAllToAgent()) return;

        if (!SyncInputDesktop()) return;

        const WORD modifiers[] = {VK_LCONTROL, VK_RCONTROL, VK_LSHIFT, VK_RSHIFT, VK_LMENU, VK_RMENU, VK_LWIN, VK_RWIN};
        for (WORD vk : modifiers)
        {
            if (GetAsyncKeyState(vk) & 0x8000)
            {
                INPUT in{};
                in.type = INPUT_KEYBOARD;
                in.ki.wVk = vk;
                in.ki.dwFlags = KEYEVENTF_KEYUP | ((vk == VK_RCONTROL || vk == VK_RMENU || vk == VK_LWIN || vk ==
                                                       VK_RWIN)
                                                       ? KEYEVENTF_EXTENDEDKEY
                                                       : 0);
                SendInput(1, &in, sizeof(INPUT));
            }
        }
    }

    bool HostInputInjector::SyncInputDesktop()
    {
        // SendInput requires playback access on the thread's desktop handle.
        if (HostSystemAgent::SyncThreadDesktopToInput(&m_LastInputDesk, DESKTOP_JOURNALPLAYBACK))
        {
            m_LoggedDesktopSyncError = false;
            return true;
        }
        const DWORD error = GetLastError();
        if (!m_LoggedDesktopSyncError)
        {
            m_LoggedDesktopSyncError = true;
            OSM_LOG_WARN("Host input could not attach to the active desktop (err=%lu)", error);
        }
        SetLastError(error);
        return false;
    }

    UINT HostInputInjector::SendInputWithDesktopRetry(INPUT& input)
    {
        SetLastError(ERROR_SUCCESS);
        const UINT sent = SendInput(1, &input, sizeof(INPUT));
        if (sent != 0 || !SyncInputDesktop()) return sent;
        SetLastError(ERROR_SUCCESS);
        return SendInput(1, &input, sizeof(INPUT));
    }

    void HostInputInjector::HandleKey(const proto::InputKeyPayload& pkt)
    {
        if (!SyncInputDesktop()) return;

        INPUT input{};
        input.type = INPUT_KEYBOARD;
        input.ki.wVk = pkt.vkCode;
        input.ki.wScan = pkt.scanCode;
        if (pkt.scanCode == 0 && pkt.vkCode != 0)
        {
            input.ki.wScan = static_cast<WORD>(MapVirtualKeyW(pkt.vkCode, MAPVK_VK_TO_VSC));
        }
        DWORD flags = 0;
        if (!pkt.isDown) flags |= KEYEVENTF_KEYUP;
        if (pkt.isExtended) flags |= KEYEVENTF_EXTENDEDKEY;
        input.ki.dwFlags = flags;
        if (SendInputWithDesktopRetry(input) == 0 && !m_LoggedSendErr)
        {
            m_LoggedSendErr = true;
            OSM_LOG_WARN("Host SendInput(keyboard) failed (err=%lu)", GetLastError());
        }
    }

    namespace
    {
        INPUT AbsoluteMouseInput(const RECT& disp, float normX, float normY, POINT& target)
        {
            constexpr double range = 65535.0;
            const int dispW = std::max(1L, disp.right - disp.left);
            const int dispH = std::max(1L, disp.bottom - disp.top);
            const int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
            const int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
            const int vw = std::max(1, GetSystemMetrics(SM_CXVIRTUALSCREEN));
            const int vh = std::max(1, GetSystemMetrics(SM_CYVIRTUALSCREEN));
            const double x = disp.left + std::clamp<double>(normX, 0.0, 1.0) * std::max(1, dispW - 1);
            const double y = disp.top + std::clamp<double>(normY, 0.0, 1.0) * std::max(1, dispH - 1);
            target = {static_cast<LONG>(std::lround(x)), static_cast<LONG>(std::lround(y))};

            INPUT input{};
            input.type = INPUT_MOUSE;
            input.mi.dx = std::clamp(std::lround((x - vx) * range / std::max(1, vw - 1)), 0L, 65535L);
            input.mi.dy = std::clamp(std::lround((y - vy) * range / std::max(1, vh - 1)), 0L, 65535L);
            input.mi.dwFlags = MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE;
            if (vx != 0 || vy != 0 || vw != dispW || vh != dispH || disp.left != 0 || disp.top != 0)
                input.mi.dwFlags |= MOUSEEVENTF_VIRTUALDESK;
            return input;
        }
    }

    void HostInputInjector::HandleMouseMove(const proto::InputMouseMovePayload& pkt)
    {
        if (m_UseVirtualMouse.load() && !pkt.isAbsolute && m_VirtualDevices && m_VirtualDevices->HasActiveHidConsumer())
        {
            int32_t dx = static_cast<int32_t>(std::lround(pkt.xOrDeltaX));
            int32_t dy = static_cast<int32_t>(std::lround(pkt.yOrDeltaY));
            if (dx != 0 || dy != 0)
            {
                m_VirtualDevices->PushMouseDelta(
                    static_cast<int16_t>(std::clamp(dx, -32767, 32767)),
                    static_cast<int16_t>(std::clamp(dy, -32767, 32767)));
            }
            return;
        }

        if (!SyncInputDesktop()) return;

        INPUT input{};
        input.type = INPUT_MOUSE;
        POINT target{};

        if (pkt.isAbsolute)
        {
            RECT disp{};
            {
                std::lock_guard<std::mutex> lock(m_RectMutex);
                disp = m_DisplayRect;
            }
            input = AbsoluteMouseInput(disp, pkt.xOrDeltaX, pkt.yOrDeltaY, target);
        }
        else
        {
            input.mi.dx = static_cast<LONG>(std::lround(pkt.xOrDeltaX));
            input.mi.dy = static_cast<LONG>(std::lround(pkt.yOrDeltaY));
            input.mi.dwFlags = MOUSEEVENTF_MOVE;
        }

        UINT sent = SendInputWithDesktopRetry(input);
        if (sent == 0)
        {
            DWORD err = GetLastError();
            if (!m_LoggedSendErr)
            {
                m_LoggedSendErr = true;
                OSM_LOG_WARN("Host SendInput(mouse move) failed (err=%lu, abs=%d)", err, pkt.isAbsolute ? 1 : 0);
            }
            if (pkt.isAbsolute)
            {
                SetCursorPos(target.x, target.y);
            }
        }
        else if (!m_LoggedFirstMove)
        {
            m_LoggedFirstMove = true;
            OSM_LOG_INFO("Host mouse input active (abs=%d)", pkt.isAbsolute ? 1 : 0);
        }
    }

    namespace
    {
        void LogSecureMouseButton(const proto::InputMouseButtonPayload& pkt,
                                  bool attached, UINT sent, DWORD error)
        {
            wchar_t desktop[64] = L"unknown";
            DWORD bytes = 0;
            GetUserObjectInformationW(GetThreadDesktop(GetCurrentThreadId()), UOI_NAME,
                                      desktop, sizeof(desktop), &bytes);
            wchar_t message[240]{};
            _snwprintf_s(message, _countof(message), _TRUNCATE,
                        L"Secure desktop mouse: button=%d down=%d seq=%d desktop=%ls attached=%d sent=%u error=%lu",
                        pkt.button, pkt.isDown != 0, pkt.hdr.reserved, desktop, attached, sent, error);
            if (HANDLE log = RegisterEventSourceW(nullptr, L"Osmium"))
            {
                const wchar_t* entries[] = {message};
                ReportEventW(log, sent ? EVENTLOG_INFORMATION_TYPE : EVENTLOG_WARNING_TYPE,
                             0, 1001, nullptr, 1, 0, entries, nullptr);
                DeregisterEventSource(log);
            }
        }
    }

    void HostInputInjector::HandleMouseButtonLocal(const proto::InputMouseButtonPayload& pkt)
    {
        const bool logSecure = !m_AllowAgentForwarding && m_SecureMouseButtonsLogged < 8 &&
            HostSystemAgent::IsInputDesktopSecure();
        if (!SyncInputDesktop())
        {
            if (logSecure)
            {
                const DWORD error = GetLastError();
                ++m_SecureMouseButtonsLogged;
                LogSecureMouseButton(pkt, false, 0, error);
            }
            return;
        }

        INPUT input{};
        input.type = INPUT_MOUSE;

        switch (pkt.button)
        {
        case 1: input.mi.dwFlags = pkt.isDown ? MOUSEEVENTF_LEFTDOWN : MOUSEEVENTF_LEFTUP;
            break;
        case 2: input.mi.dwFlags = pkt.isDown ? MOUSEEVENTF_MIDDLEDOWN : MOUSEEVENTF_MIDDLEUP;
            break;
        case 3: input.mi.dwFlags = pkt.isDown ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_RIGHTUP;
            break;
        case 4: input.mi.dwFlags = pkt.isDown ? MOUSEEVENTF_XDOWN : MOUSEEVENTF_XUP;
            input.mi.mouseData = XBUTTON1;
            break;
        case 5: input.mi.dwFlags = pkt.isDown ? MOUSEEVENTF_XDOWN : MOUSEEVENTF_XUP;
            input.mi.mouseData = XBUTTON2;
            break;
        default: return;
        }

        const UINT sent = SendInputWithDesktopRetry(input);
        const DWORD error = sent == 0 ? GetLastError() : ERROR_SUCCESS;
        if (logSecure)
        {
            ++m_SecureMouseButtonsLogged;
            LogSecureMouseButton(pkt, true, sent, error);
        }
        if (sent == 0 && !m_LoggedSendErr)
        {
            m_LoggedSendErr = true;
            OSM_LOG_WARN("Host SendInput(mouse button %u) failed (err=%lu)", pkt.button, error);
        }
    }

    void HostInputInjector::HandleMouseWheel(const proto::InputMouseWheelPayload& pkt)
    {
        if (m_UseVirtualMouse.load() && m_VirtualDevices && m_VirtualDevices->HasActiveHidConsumer())
        {
            m_WheelAccumY += static_cast<int32_t>(pkt.deltaY);
            int32_t stepsY = m_WheelAccumY / WHEEL_DELTA;
            m_WheelAccumY -= stepsY * WHEEL_DELTA;

            m_WheelAccumX += static_cast<int32_t>(pkt.deltaX);
            int32_t stepsX = m_WheelAccumX / WHEEL_DELTA;
            m_WheelAccumX -= stepsX * WHEEL_DELTA;

            if (stepsY != 0 || stepsX != 0)
            {
                m_VirtualDevices->PushMouseWheel(
                    static_cast<int8_t>(std::clamp<int32_t>(stepsY, -127, 127)),
                    static_cast<int8_t>(std::clamp<int32_t>(stepsX, -127, 127)));
            }
            return;
        }

        if (!SyncInputDesktop()) return;

        if (pkt.deltaY != 0)
        {
            INPUT input{};
            input.type = INPUT_MOUSE;
            input.mi.dwFlags = MOUSEEVENTF_WHEEL;
            input.mi.mouseData = static_cast<DWORD>(static_cast<int32_t>(pkt.deltaY));
            SendInputWithDesktopRetry(input);
        }
        if (pkt.deltaX != 0)
        {
            INPUT input{};
            input.type = INPUT_MOUSE;
            input.mi.dwFlags = MOUSEEVENTF_HWHEEL;
            input.mi.mouseData = static_cast<DWORD>(static_cast<int32_t>(pkt.deltaX));
            SendInputWithDesktopRetry(input);
        }
    }

    void HostInputInjector::HandleUnicodeText(const uint8_t* data, size_t len)
    {
        if (len <= sizeof(proto::AppPacketHeader)) return;
        if (!SyncInputDesktop()) return;

        const char* utf8 = reinterpret_cast<const char*>(data + sizeof(proto::AppPacketHeader));
        int utf8Len = static_cast<int>(len - sizeof(proto::AppPacketHeader));

        int wlen = MultiByteToWideChar(CP_UTF8, 0, utf8, utf8Len, nullptr, 0);
        if (wlen <= 0) return;
        std::wstring wide(static_cast<size_t>(wlen), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, utf8, utf8Len, wide.data(), wlen);


        const bool secureDesktop = HostSystemAgent::IsInputDesktopSecure();
        const HWND foreground = secureDesktop ? GetForegroundWindow() : nullptr;
        const DWORD foregroundThread = foreground ? GetWindowThreadProcessId(foreground, nullptr) : 0;
        const HKL layout = GetKeyboardLayout(foregroundThread);
        std::vector<INPUT> inputs;
        inputs.reserve(wide.size() * 4);
        auto pushKey = [&](WORD vk, bool up)
        {
            INPUT in{};
            in.type = INPUT_KEYBOARD;
            in.ki.wVk = vk;
            in.ki.wScan = static_cast<WORD>(MapVirtualKeyExW(vk, MAPVK_VK_TO_VSC, layout));
            in.ki.dwFlags = up ? KEYEVENTF_KEYUP : 0;
            inputs.push_back(in);
        };

        for (wchar_t ch : wide)
        {
            const SHORT mapped = (secureDesktop && ch >= 0x20 && ch < 0x7F) ? VkKeyScanExW(ch, layout) : -1;

            if (mapped != -1 && (HIBYTE(mapped) & ~1) == 0)
            {
                const WORD vk = LOBYTE(mapped);
                const bool shift = (HIBYTE(mapped) & 1) != 0;
                if (shift) pushKey(VK_LSHIFT, false);
                pushKey(vk, false);
                pushKey(vk, true);
                if (shift) pushKey(VK_LSHIFT, true);
                continue;
            }

            INPUT down{};
            down.type = INPUT_KEYBOARD;
            down.ki.wScan = ch;
            down.ki.dwFlags = KEYEVENTF_UNICODE;
            inputs.push_back(down);

            INPUT up = down;
            up.ki.dwFlags = KEYEVENTF_UNICODE | KEYEVENTF_KEYUP;
            inputs.push_back(up);
        }

        if (!inputs.empty())
        {
            const UINT count = static_cast<UINT>(inputs.size());
            if (SendInput(count, inputs.data(), sizeof(INPUT)) != count && !m_LoggedSendErr)
            {
                m_LoggedSendErr = true;
                OSM_LOG_WARN("Host SendInput(text) failed (err=%lu)", GetLastError());
            }
        }
    }

    void HostInputInjector::HandleTouch(const uint8_t* data, size_t len)
    {
        if (HostSystemAgent::IsInputDesktopSecure())
        {
            HandleSecureTouch(data, len);
            return;
        }
        m_SecureTouchDown.reset();
        m_LastSecureTouchEdge.reset();
        HostTouchInjector* touch = nullptr;
        {
            std::lock_guard<std::mutex> lock(m_RectMutex);
            if (!m_Touch)
            {
                if (!HostTouchInjector::IsSupported()) return;
                m_Touch = std::make_unique<HostTouchInjector>();
                m_Touch->SetTargetDisplayRect(m_DisplayRect);
            }
            touch = m_Touch.get();
        }
        touch->Submit(data, len);
    }

    void HostInputInjector::HandleSecureTouch(const uint8_t* data, size_t len)
    {
        const auto* pkt = reinterpret_cast<const proto::InputTouchPayload*>(data);
        if (len < proto::kInputTouchHeaderSize + sizeof(proto::InputTouchContact) ||
            pkt->count != 1)
        {
            m_SecureTouchDown.reset();
            return;
        }

        const auto& contact = pkt->contacts[0];
        if (!std::isfinite(contact.x) || !std::isfinite(contact.y))
        {
            m_SecureTouchDown.reset();
            return;
        }

        // A client can send native touch before it learns the desktop changed.
        // Click only for a complete single-finger tap on this desktop.
        const auto phase = static_cast<proto::TouchPhase>(contact.phase);
        if (m_LastSecureTouchEdge &&
            static_cast<int16_t>(pkt->seq - *m_LastSecureTouchEdge) <= 0)
        {
            return;
        }
        if (phase != proto::TouchPhase::Move) m_LastSecureTouchEdge = pkt->seq;
        if (phase == proto::TouchPhase::Down)
        {
            m_SecureTouchDown = contact;
            return;
        }
        if (!m_SecureTouchDown || contact.id != m_SecureTouchDown->id)
        {
            return;
        }
        if (phase == proto::TouchPhase::Cancel ||
            std::abs(contact.x - m_SecureTouchDown->x) > 0.02f ||
            std::abs(contact.y - m_SecureTouchDown->y) > 0.02f)
        {
            m_SecureTouchDown.reset();
            return;
        }
        if (phase != proto::TouchPhase::Up) return;

        const auto down = *m_SecureTouchDown;
        m_SecureTouchDown.reset();
        if (!SyncInputDesktop() || !HostSystemAgent::IsInputDesktopSecure()) return;

        RECT display{};
        {
            std::lock_guard<std::mutex> lock(m_RectMutex);
            display = m_DisplayRect;
        }
        POINT target{};
        INPUT click[2]{AbsoluteMouseInput(display, down.x, down.y, target), {}};
        click[0].mi.dwFlags |= MOUSEEVENTF_LEFTDOWN;
        click[1].type = INPUT_MOUSE;
        click[1].mi.dwFlags = MOUSEEVENTF_LEFTUP;
        const UINT sent = SendInput(2, click, sizeof(INPUT));
        if (sent == 1) SendInputWithDesktopRetry(click[1]);
        if (sent != 2 && !m_LoggedSendErr)
        {
            m_LoggedSendErr = true;
            OSM_LOG_WARN("Secure desktop touch-to-click injection sent %u of 2 events", sent);
        }
    }

    void HostInputInjector::HandleGamepad(const proto::InputGamepadPayload& pkt)
    {
        if (!m_VirtualDevices) return;
        VirtualGamepadReport rpt{};
        rpt.buttonsMask = pkt.buttonsMask;
        rpt.leftTrigger = pkt.leftTrigger;
        rpt.rightTrigger = pkt.rightTrigger;
        rpt.leftThumbX = pkt.leftThumbX;
        rpt.leftThumbY = pkt.leftThumbY;
        rpt.rightThumbX = pkt.rightThumbX;
        rpt.rightThumbY = pkt.rightThumbY;
        m_VirtualDevices->SubmitGamepadState(pkt.controllerIndex, pkt.connected != 0, rpt);
    }
}
