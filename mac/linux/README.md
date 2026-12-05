# Osmium for Linux

Linux x86_64 (`amd64`) 和 ARM64 (`aarch64`) 共用仓库的 Flutter 桌面工程和连接协议。可用设备码和验证码连接其他 Osmium 设备，也可在 X11 桌面会话开启「允许远程控制」。应用使用已有的加密传输，支持直连及中继。

Linux 受控端通过 X11 采集屏幕并转发键鼠，支持仅观看和显示器切换。Wayland 会话可用作主控，作为被控端时需登录 X11 会话。视频使用 FFmpeg 软件编解码，支持 SDR H.264 和 HEVC，主控还可在 FFmpeg 提供对应解码器时播放 AV1。视频配置上限为直连 3840×2160 / 60 FPS、中继 1920×1080 / 60 FPS，实际帧率取决于设备算力。音频使用 PulseAudio 接口，兼容 PipeWire 的 PulseAudio 服务。Linux 版支持纯文本剪贴板和手动文件传输。游戏手柄、隐私屏、虚拟显示器和登录前受控属于当前 Linux 版的未实现功能。

## 从源码构建

在 Ubuntu 24.04 的 x86_64 或 ARM64 系统上安装以下依赖。Flutter 使用仓库固定的 3.47.9 版本。ARM64 可从 Flutter 的 Git 标签安装 SDK，再运行 `flutter precache --linux`。

```sh
sudo apt-get update
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev libjsoncpp-dev \
  libavcodec-dev libavutil-dev libswscale-dev libpulse-dev \
  libx11-xcb-dev libxrandr-dev libxfixes-dev libxtst-dev

git submodule update --init --recursive
cd mac
flutter pub get --enforce-lockfile
flutter build linux --release --no-pub
```

构建目录为 `mac/build/linux/x64/release/bundle` 或 `mac/build/linux/arm64/release/bundle`。GitHub Actions 的 **Build Linux** 在两种架构上分别运行构建，并输出相应的压缩包和 SHA-256 校验文件。

## 运行

在 Ubuntu 24.04 上运行已解包的客户端需要 GTK 3、FFmpeg 和以下运行库。桌面会话还需提供 Secret Service 以保存登录信息，例如 GNOME Keyring。文件选择器使用 `zenity` 或 `kdialog`。

```sh
sudo apt-get install libgtk-3-0t64 libsecret-1-0 libjsoncpp25 libavcodec60 libavutil58 libswscale7 \
  libpulse0 libx11-xcb1 libxrandr2 libxfixes3 libxtst6 zenity
./osmium
```

请保留应用目录中的 `data/` 和 `lib/`。ARM64 桌面使用 Skia 渲染，兼容软件 OpenGL。人机验证会在系统浏览器中打开。

## 验证

```sh
cd mac
flutter test --no-pub
cmake -S linux/engine -B build/linux-session-test -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build/linux-session-test --target osmium_linux_session_test
XDG_SESSION_TYPE=x11 xvfb-run -a -s '-screen 0 800x600x24' \
  build/linux-session-test/osmium_linux_session_test
```

回归测试在隔离的 X11 显示中完成加密握手、屏幕捕获、视频编解码、键鼠控制和仅观看权限验证。运行测试需安装 `xvfb` 和 `xauth`。
