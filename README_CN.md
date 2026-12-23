<div align="center">

<img src="assets/app-icon.png" width="112" height="112" alt="Launcher 应用图标" />

<h1>Launcher</h1>

<p>
  <strong>原生 macOS 启动台</strong><br/>
  纯 AppKit · 透明液态玻璃图标 · 复古拟物设置页 · 100% 本地运行
</p>

<p>
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

<p>
  <code>macOS 13.0+</code> · <code>Apple Silicon &amp; Intel</code> · <code>纯 AppKit（零 SwiftUI）</code> · <code>Homebrew Cask</code>
</p>

<p>
  <a href="https://github.com/1xdali/Launcher/releases/download/v1.0.4/Launcher-1.0.4.dmg"><strong>↓ 下载 Mac 安装包（.dmg）</strong></a> ·
  <a href="https://github.com/1xdali/Launcher/releases">所有版本</a>
</p>

<br/>

<img src="assets/launchpad-home.png" width="820" alt="Launcher 全屏启动台界面" />

<img src="assets/clear-icons.png" width="400" alt="彩色背景上的透明图标渲染近照" />
<img src="assets/settings-vintage.png" width="400" alt="带实时预览的复古设置窗口" />

</div>

---

## 安装

### 直接下载（推荐）

1. [下载磁盘镜像](https://github.com/1xdali/Launcher/releases/download/v1.0.4/Launcher-1.0.4.dmg)。
2. 打开镜像，把 **Launcher.app** 拖进「应用程序」。
3. 在「应用程序」中打开 Launcher。发行包采用 ad-hoc 签名。若 macOS 提示无法验证开发者，请参阅 [Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)。

### Homebrew Cask

```bash
brew tap 1xdali/launcher https://github.com/1xdali/Launcher.git
brew trust 1xdali/launcher
brew install --cask launcher
```

后续更新或卸载：

```bash
brew upgrade --cask launcher
brew uninstall --cask launcher
```

---

## 核心功能

### 全屏网格与透明图标
- **自定义布局**：自由调整行列数（默认 `7 × 5`），支持拖拽排序、跨页移动，以及拖放合并创建文件夹。
- **图标样式**：支持 **默认** 与 **透明（液态玻璃）** 两种图标风格，并提供 **火箭**、**网格**、**层叠** 3 款应用图标及深/浅色切换。
- **动态系统图标**：日历图标实时显示当前星期与日期，时钟图标实时走针。

### 文件夹动画
- **Hero-Morph 缩放**：点击文件夹从网格图标原位丝滑展开与收起，展开与收回速度对称一致。
- **细节显示开关**：支持调暗背景、自定义壁纸/实时桌面壁纸、隐藏应用名称、显示程序坞、通知角标与运行指示点。

### 复古苹果拟物风格设置页
致敬经典 iOS 1–6 拟物化设计，配备条纹背景、质感滑块开关、老式 Aqua 窗口红黄绿按钮与顶部实时启动台预览。

### 极速搜索与灵活触发
- **即时模糊搜索**：打开启动台直接打字即可搜索应用，支持英文、中文与拼音首字母匹配，按 `回车` 立即启动。
- **多方式唤起**：支持 **触发角**、**触控板捏合手势**、**程序坞** 与 **菜单栏** 入口，可指定在指针所在屏或主屏幕打开。
- **中英双语界面**：默认跟随系统语言，也可在设置中随时切换。

---

## 快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `直接输入` | 模糊搜索所有已安装应用（支持拼音） |
| `方向键` | 在网格图标或搜索结果间移动选择 |
| `左` / `右` 键或触控板滑动 | 切换启动台页面 |
| `Return` | 启动选中应用或展开文件夹 |
| `Esc` | 清空搜索、收起文件夹或退出启动台 |

---

## 隐私与性能

- **纯 AppKit + QuartzCore**：零 SwiftUI 依赖，启动迅速、内存占用低，动画全程流畅跟手。
- **100% 本地离线**：无账号登录、无埋点统计、无任何联网请求，所有布局与偏好设置均保存在本机。
- **双架构支持**：支持 macOS 13.0 (Ventura) 及以上系统，兼容 Apple Silicon 与 Intel 芯片。

---

## 从源码构建

需要 macOS 13.0+ 与 Xcode 命令行工具（`swiftc`）。

```bash
git clone https://github.com/1xdali/Launcher.git
cd Launcher

# 构建当前架构版本
bash build.sh

# 构建通用二进制版本（Apple Silicon + Intel）
bash build.sh --universal

# 打包为可直接拖入 Applications 的 .dmg
bash package-dmg.sh
```

### 目录结构

```text
Sources/
├── App/                 # AppDelegate、应用入口、菜单栏与生命周期
├── Core/
│   ├── Models/          # 应用、文件夹、布局与偏好设置数据模型
│   ├── Search/          # 模糊搜索与拼音匹配引擎
│   └── Store/           # 布局持久化与状态管理
├── Features/
│   ├── Launchpad/       # 全屏窗口、网格视图、图标瓦片与文件夹浮层
│   └── Settings/        # 复古拟物设置窗口与实时预览
└── Services/
    ├── Rendering/       # 图标渲染、透明玻璃效果与动态图标
    └── System/          # 应用扫描、触发角与触控板手势监听
```
