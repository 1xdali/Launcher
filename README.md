<div align="center">

<img src="assets/app-icon.png" width="112" height="112" alt="Launcher App Icon" />

<h1>Launcher</h1>

<p>
  <strong>A native app launcher for macOS</strong><br/>
  Pure AppKit · Liquid Glass Icons · Classic Apple Settings · 100% Local
</p>

<p>
  <strong>English</strong> · <a href="README_CN.md">简体中文</a>
</p>

<p>
  <code>macOS 13.0+</code> · <code>Apple Silicon &amp; Intel</code> · <code>Pure AppKit (Zero SwiftUI)</code> · <code>Homebrew Cask</code>
</p>

<p>
  <a href="https://github.com/1xdali/Launcher/releases/download/v1.0.4/Launcher-1.0.4.dmg"><strong>↓ Download for Mac (.dmg)</strong></a> ·
  <a href="https://github.com/1xdali/Launcher/releases">All releases</a>
</p>

<br/>

<img src="assets/launchpad-home.png" width="820" alt="Launcher Full-Screen Launchpad Grid" />

<img src="assets/clear-icons.png" width="400" alt="Clear icon rendering on a colored background" />
<img src="assets/settings-vintage.png" width="400" alt="Retro settings window with live preview" />

</div>

---

## Installation

### Direct Download (Recommended)

1. [Download the disk image](https://github.com/1xdali/Launcher/releases/download/v1.0.4/Launcher-1.0.4.dmg).
2. Open it and drag **Launcher.app** into **Applications**.
3. Open **Launcher** from Applications. This build uses ad-hoc signing. If macOS warns about an unidentified developer, see [Apple’s first-launch instructions](https://support.apple.com/en-us/102445).

### Homebrew Cask

```bash
brew tap 1xdali/launcher https://github.com/1xdali/Launcher.git
brew trust 1xdali/launcher
brew install --cask launcher
```

Update or uninstall anytime:

```bash
brew upgrade --cask launcher
brew uninstall --cask launcher
```

---

## Features

### Full-Screen Grid & Liquid Glass Icons
- **Customizable Layout**: Freely adjust rows and columns (default `7 × 5`), drag and drop icons to reorder across pages, or drop one app onto another to create folders.
- **Icon Styles**: Switch between **Default** and **Clear (Liquid Glass)** icon rendering, plus 3 built-in Launcher app icon styles (**Rocket**, **Grid**, **Stack**) with Light and Dark variants.
- **Live System Icons**: Calendar displays the current weekday and date; Clock renders live sweeping hands in real time.

### Folder animations
- **Hero-Morph Animations**: Opening and closing folders animate smoothly from the folder's exact grid tile position with symmetric open/close pacing.
- **Instant Dismissal & Focus Control**: Configure click-outside or focus-loss behavior, dimmed wallpaper backdrop, Dock visibility, notification badges, and running-app indicators.

### Classic Apple Skeuomorphic Settings
A handcrafted iOS 1–6 inspired Preferences window with pinstripes, tactile toggles, classic Aqua window controls, and a real-time Launchpad preview.

### Fast Search & Flexible Triggers
- **Instant Fuzzy Search**: Start typing immediately to filter apps by English name, Chinese name, or Pinyin initials, then press `Return` to launch.
- **Native Triggers**: Open via **Hot Corners**, **Trackpad Pinch Gesture**, **Dock**, or **Menu Bar**—and choose whether Launcher opens on the active cursor screen or the primary display.
- **Bilingual UI**: Automatically follows system language or switches manually between English and Simplified Chinese.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Type anywhere` | Instant fuzzy search across all installed apps |
| `Arrow Keys` | Navigate grid icons and search results |
| `Left` / `Right` or Trackpad Swipe | Switch Launchpad pages |
| `Return` | Launch the selected app or open folder |
| `Esc` | Clear search, close open folder, or dismiss Launcher |

---

## Privacy & Performance

- **Pure AppKit & QuartzCore**: Built with zero SwiftUI overhead.
- **100% Local & Offline**: No accounts, no analytics, no telemetry, and no network requests. All layout preferences stay on your Mac.
- **Universal Binary Ready**: Supports macOS 13.0 (Ventura) and later on both Apple Silicon and Intel Macs.

---

## Build from Source

Requires macOS 13.0+ and Xcode Command Line Tools (`swiftc`).

```bash
git clone https://github.com/1xdali/Launcher.git
cd Launcher

# Build for current architecture
bash build.sh

# Build a Universal binary (Apple Silicon + Intel)
bash build.sh --universal

# Package a drag-to-Applications .dmg
bash package-dmg.sh
```

### Directory Structure

```text
Sources/
├── App/                 # AppDelegate, entry point, menu bar & lifecycle
├── Core/
│   ├── Models/          # AppItem, FolderItem, layout & preference models
│   ├── Search/          # Fuzzy & Pinyin search engine
│   └── Store/           # Persistence & grid state management
├── Features/
│   ├── Launchpad/       # Full-screen window, grid, tiles & folder overlay
│   └── Settings/        # Classic skeuomorphic Settings UI & live preview
└── Services/
    ├── Rendering/       # IconRenderer, Clear/Glass effects & live icons
    └── System/          # App discovery, hot corners & trackpad gestures
```
