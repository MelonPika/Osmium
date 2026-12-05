#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace osmium::linux_desktop {

struct DisplayInfo {
    int x;
    int y;
    int width;
    int height;
    bool primary;
    std::string name;
};

__attribute__((visibility("default"))) int X11Permissions();
__attribute__((visibility("default"))) std::vector<DisplayInfo> X11Displays();

} // namespace osmium::linux_desktop
