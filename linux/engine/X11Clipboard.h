#pragma once

#include <string_view>

namespace osmium::linux_desktop {

bool CopyTextToX11Clipboard(std::string_view text);

} // namespace osmium::linux_desktop
