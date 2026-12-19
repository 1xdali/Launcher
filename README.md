<div align="center">

# Launcher

**A fast, native macOS Launchpad replacement built in pure AppKit — featuring Liquid Glass icons, customizable grids, silky folder animations, and a classic iOS skeuomorphic Settings panel.**

[English](README.md) · [简体中文](README_CN.md)

`macOS 13.0+` · `Pure AppKit (Zero SwiftUI)` · `Apple Silicon & Intel`

### [⬇️ Download Latest Release (.dmg / .zip)](../../releases/latest)

*No terminal required — download from GitHub Releases, drag **Launcher.app** into **Applications**, and launch.*

</div>

---

## Screenshots

<p align="center">
  <img src="assets/settings-vintage.png" alt="Classic iOS Skeuomorphic Settings & Live Launchpad Preview" width="820" />
</p>

<!-- Drop a full-screen Clear / Liquid Glass screenshot at assets/launchpad-clear.png and uncomment below:
<p align="center">
  <img src="assets/launchpad-clear.png" alt="Liquid Glass Clear Icons Mode" width="820" />
</p>
-->

## Features

- **Pure AppKit, Zero SwiftUI** — Native `NSWindow` + `CALayer` rendering for instant startup, low memory footprint, and 120fps ProMotion animations.
- **Default & Clear (Liquid Glass) Icons** — Switch between standard macOS icons and translucent iOS 26-style Liquid Glass icons with one click (`⌘1` / `⌘2`).
- **Customizable Grid** — Freely configure columns (`4–10`) and rows (`3–8`) with a live WYSIWYG preview.
- **Silky Hero-Morph Folders** — Folders expand directly from their icon slot and collapse back smoothly at symmetric speed, with drag-and-drop creation, reordering, and inline renaming.
- **Classic Apple Skeuomorphic Settings** — Vintage iOS 1–6 grouped pinstripes, glossy icons, rectangular `ON`/`OFF` switches, and Aqua traffic-light buttons (with Light & Dark mode support).
- **Instant Fuzzy Search & Live Icons** — Type anywhere to filter apps, see live Clock & Calendar icons, notification badges, and running indicators.
- **Trackpad Pinch & Hot Corners** — Trigger Launcher with a 4-finger trackpad pinch, hot corner, Dock icon, or menu bar icon.
- **Bilingual UI** — Full English and Simplified Chinese support with instant switching.

## Installation

### Option 1: Direct Download (Recommended for Most Users)

1. Open [**GitHub Releases**](../../releases/latest) and download the latest `.dmg` (or `.zip`).
2. Open the downloaded file and drag **Launcher.app** into your **Applications** folder.
3. Open **Launcher** from Applications.

> **First-launch note:** Releases are currently ad-hoc signed (not notarized with Apple). If macOS blocks the first launch, open **System Settings → Privacy & Security** and click **Open Anyway** next to Launcher.

### Option 2: Homebrew

Supports Apple Silicon and Intel Macs running macOS 13 (Ventura) or later:

```bash
brew tap 1xdali/launcher https://github.com/1xdali/Launcher.git
brew trust 1xdali/launcher
brew install --cask launcher
```

*(If your Homebrew version does not have `brew trust`, run the first and third commands.)*

To upgrade:

```bash
brew update
brew upgrade --cask launcher
```

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| Type anywhere / `⌘F` | Fuzzy search apps |
| `⌘1` / `⌘2` | Switch Default / Clear (Liquid Glass) icon style |
| `⌘E` | Edit & reorder pages |
| `⌘,` | Open Settings |
| `⌘Z` / `⇧⌘Z` | Undo / Redo layout changes |
| `Esc` | Close folder / clear search / dismiss Launcher |

## Build from Source

Requires Xcode Command Line Tools (`xcode-select --install`):

```bash
# Build for current architecture
bash build.sh

# Build Universal binary (Apple Silicon + Intel)
bash build.sh --universal

# Package a distributable .dmg
bash package-dmg.sh
```
