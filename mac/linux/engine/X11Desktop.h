#pragma once

#include "LinuxDesktop.h"
#include <array>
#include <memory>

extern "C" {
#include <libavutil/pixfmt.h>
}

namespace osmium::linux_desktop {

struct X11Frame {
    AVPixelFormat format = AV_PIX_FMT_NONE;
    int stride = 0;
    std::vector<uint8_t> pixels;
};

class X11Desktop {
public:
    X11Desktop();
    ~X11Desktop();
    bool Open();
    bool AllowsInput() const;
    std::vector<DisplayInfo> Displays();
    bool Capture(const DisplayInfo&, bool withCursor, X11Frame&);
    void Move(const DisplayInfo&, bool absolute, double x, double y);
    void Key(uint16_t vk, bool down, bool extended = false);
    void Button(unsigned index, bool down);
    void Scroll(int deltaX, int deltaY);
    void SyncInput(const uint8_t (&keys)[32], uint8_t mouseButtons);
    void ReleaseInput();

private:
    struct Connection;
    std::unique_ptr<Connection> x_;
    std::array<unsigned, 256> keys_{};
    std::array<bool, 5> buttons_{};
};

} // namespace osmium::linux_desktop
