<div align="center">

# Launcher

**纯 AppKit 打造的原生 macOS 启动台替代工具 —— 支持透明液态玻璃图标、自定义网格行列、丝滑文件夹展开动画，以及经典老式苹果拟物设置页。**

[English](README.md) · [简体中文](README_CN.md)

`macOS 13.0+` · `纯 AppKit（零 SwiftUI）` · `Apple 芯片与 Intel`

### [⬇️ 前往 Releases 直接下载安装包（.dmg / .zip）](../../releases/latest)

*普通 Mac 用户无需命令行 —— 下载后打开，将 **Launcher.app** 拖入「应用程序」即可使用。*

</div>

---

## 界面预览

<p align="center">
  <img src="assets/settings-vintage.png" alt="经典老式苹果拟物设置页与实时启动台预览" width="820" />
</p>

<!-- 将透明图标全屏截图保存为 assets/launchpad-clear.png 后取消下方注释即可展示：
<p align="center">
  <img src="assets/launchpad-clear.png" alt="透明液态玻璃图标模式" width="820" />
</p>
-->

## 核心特性

- **纯 AppKit 零 SwiftUI**：原生 `NSWindow` + `CALayer` 渲染，启动迅速、内存占用低，ProMotion 高刷屏满帧运行。
- **默认 / 透明（液态玻璃）双图标风格**：一键在原生图标与 iOS 26 风格通透玻璃图标之间切换（快捷键 `⌘1` / `⌘2`）。
- **自定义网格布局**：自由调节列数（`4–10`）与行数（`3–8`），设置页内置实时预览，所见即所得。
- **丝滑文件夹动效**：点击文件夹直接从原图标位置平滑放大展开，展开与收起速度对称，支持拖拽建夹、排序与重命名。
- **经典老式苹果拟物设置页**：致敬 iOS 1–6 的钢蓝高光导航栏、竖条纹背景、圆角分组卡片、矩形 `ON`/`OFF` 开关与 Aqua 玻璃球窗口按钮（同时适配浅色/深色模式）。
- **实时搜索与动态图标**：任意键直接模糊搜索应用，支持动态时钟与日历图标、通知角标与运行指示点。
- **多种呼出方式**：支持触控板四指捏合、屏幕触发角、程序坞图标与菜单栏图标。
- **中英文双语界面**：支持跟随系统或一键切换中文 / English。

## 安装方式

### 方式一：直接下载安装（推荐普通用户）

1. 打开 [**GitHub Releases**](../../releases/latest)，下载最新版本的 `.dmg`（或 `.zip`）安装包。
2. 双击打开，将 **Launcher.app** 拖入「应用程序（Applications）」文件夹。
3. 从「应用程序」启动 **Launcher**。

> **首次打开提示：** 当前发行包使用 ad-hoc 签名，未经 Apple 公证。若 macOS 首次提示无法打开，前往 **系统设置 → 隐私与安全性**，在 Launcher 旁点击 **仍要打开** 即可。

### 方式二：使用 Homebrew 安装

支持运行 macOS 13（Ventura）或更新版本的 Apple 芯片与 Intel Mac：

```bash
brew tap 1xdali/launcher https://github.com/1xdali/Launcher.git
brew trust 1xdali/launcher
brew install --cask launcher
```

*（如果你的 Homebrew 版本没有 `brew trust` 命令，直接运行第一行和第三行即可。）*

升级命令：

```bash
brew update
brew upgrade --cask launcher
```

## 常用快捷键

| 快捷键 | 功能 |
| --- | --- |
| 直接输入 / `⌘F` | 模糊搜索应用 |
| `⌘1` / `⌘2` | 切换默认 / 透明图标风格 |
| `⌘E` | 编辑与调整页面顺序 |
| `⌘,` | 打开设置页 |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做布局修改 |
| `Esc` | 关闭文件夹 / 清空搜索 / 退出启动台 |

## 从源码构建

安装 Xcode 命令行工具（`xcode-select --install`）后运行：

```bash
# 构建当前架构
bash build.sh

# 构建通用版本（Apple Silicon + Intel）
bash build.sh --universal

# 一键打包 .dmg 安装镜像
bash package-dmg.sh
```
