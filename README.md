# Launcher

Launcher 是一个原生 macOS 启动台，支持应用搜索、文件夹、透明图标和自定义背景。

## 使用 Homebrew 安装

支持运行 macOS 13 或更新版本的 Apple 芯片和 Intel Mac。

```bash
brew tap 1xdali/launcher https://github.com/1xdali/Launcher.git
brew trust 1xdali/launcher
brew install --cask launcher
```

如果你的 Homebrew 版本还没有 `brew trust` 命令，运行第一行和最后一行即可。

安装后，从「应用程序」打开 Launcher。当前发行包使用 ad-hoc 签名，未经 Apple 公证。若 macOS 首次阻止打开，可在「系统设置 → 隐私与安全性」中为 Launcher 选择「仍要打开」。

升级时运行以下命令。

```bash
brew update
brew upgrade --cask launcher
```

## 从源码构建

安装 Xcode 命令行工具后，运行 `bash build.sh`，产物为项目根目录的 `Launcher.app`。使用 `bash build.sh --universal` 可同时构建 Apple 芯片和 Intel 版本。
