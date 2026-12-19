# AGENTS.md — Launcher Project Guidelines

## UI Framework Constraint (Strict)
- **不允许使用 SwiftUI（No SwiftUI allowed）。**
- **只允许使用 AppKit 或 UIKit** 构建所有界面与动效（本项目为 macOS 原生应用，统一使用纯 AppKit + QuartzCore / CoreImage）。
- `build.sh` 会在编译前自动扫描 `Sources/` 目录，若检测到任何 `SwiftUI` 引用将直接中断构建。

## Architecture & Directory Structure
```text
Sources/
├── App/
│   ├── main.swift
│   └── AppDelegate.swift
├── Core/
│   ├── Models/LauncherModels.swift
│   ├── Store/LayoutStore.swift
│   └── Search/FuzzySearch.swift
├── Services/
│   ├── Input/        (HotKeyManager, TrackpadPinchMonitor, TrackpadPinchRecognizer)
│   ├── Rendering/    (IconRenderer, DockIconArtwork, LauncherBackdropView)
│   └── System/       (BadgeMonitor, ProtectedFolders)
└── Features/
    ├── Launchpad/
    │   ├── LauncherWindow.swift
    │   ├── LauncherViewController.swift
    │   ├── Grid/     (AppTileView, GridPageView, DraggedIconView, PageMotion)
    │   ├── Controls/ (SearchBarView, PageControlView, IconStyleControlView)
    │   └── Overlays/ (FolderOverlayView, EditPagesOverlayView)
    └── Settings/
        ├── SettingsWindowController.swift
        ├── SettingsComponents.swift
        └── LaunchpadLivePreviewView.swift
```

## Design & Interaction Principles
- **所见即所得的设置体验**：设置界面采用单页实时预览（Live Preview Studio）+ Bento 卡片控制区，不拆分为传统左侧边栏多 Tab 结构；所有外观、图标样式、角标、运行点、程序坞与触发角改动均在顶部预览舞台实时反映。
- **精确命中检测**：启动台及文件夹内每个应用图标的点击/拖拽识别区仅覆盖可见圆角图标本体与实际渲染的应用名称文字，禁止将整个网格单元格作为识别区。
- **双语与无障碍**：所有可见文案使用 `L(english, chinese)` 支持中英文即时切换，保持完整深浅色模式与 VoiceOver / 键盘焦点支持。

## Build & Verification
- 使用 `bash build.sh` 进行 Release 编译、零 SwiftUI 校验与 ad-hoc 签名打包，产物输出至根目录 `Launcher.app`。
- 修改 `Sources/` 目录结构时，需同步确认 `build.sh` 中的图标生成源文件路径。
