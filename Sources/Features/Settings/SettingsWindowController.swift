import AppKit
import QuartzCore
import UniformTypeIdentifiers

final class SettingsWindowController: NSWindowController {
    private struct CardArtwork: Equatable {
        let sample: AppItem?
        let scale: CGFloat
        let darkDock: Bool
    }

    private let canvas = VintagePinstripeCanvas()
    private let navBar = VintageNavBar()
    private let livePreviewView = LaunchpadLivePreviewView()

    private var displayedLanguage: AppLanguage?
    private var requestedCardArtwork: CardArtwork?
    private let cardRenderQueue = DispatchQueue(label: "Launcher.settingsCards", qos: .userInitiated)
    private var hasCheckedSystemGesture = false

    private let gridColumnsStepper = VintageStepper()
    private let gridRowsStepper = VintageStepper()
    private let launchAtLoginSwitch = VintageSwitch()
    private let darkDockToggle = VintageGlossyButton(frame: .zero, title: "", style: .silver)
    private let wallpaperSourceLabel = NSTextField(labelWithString: "")
    private let useDesktopWallpaperButton = VintageGlossyButton(frame: .zero, title: "", style: .silver)
    private let chooseWallpaperButton = VintageGlossyButton(frame: .zero, title: "", style: .blue)
    private var isImportingWallpaper = false

    private let languagePicker = VintageValuePopUp()
    private let hotCornerPicker = VintageValuePopUp()
    private let openOnSegmented = VintageSegmentedControl()
    private let closeInactivePicker = VintageValuePopUp()
    private let showAppIconSegmented = VintageSegmentedControl()

    private let pinchSwitch = VintageSwitch()
    private let gestureStatusDot = NSView()
    private let gestureStatusDetail = NSTextField(labelWithString: "")
    private let gestureActionButton = VintageGlossyButton(frame: .zero, title: "", style: .silver)
    private let refreshButton = VintageGlossyButton(frame: .zero, title: "", style: .silver)
    private let resetButton = VintageGlossyButton(frame: .zero, title: "", style: .red)

    private var isSystemGestureDisabled: Bool?
    private var isCheckingGesture = false
    private var isChangingGesture = false
    private var gestureChangeFailed = false

    private var displayToggles: [WritableKeyPath<LauncherPreferences, Bool>: VintageSwitch] = [:]
    private var dockIconButtons: [DockIconStyle: VintageSpecimenCard] = [:]
    private var iconStyleButtons: [IconStyle: VintageSpecimenCard] = [:]

    init() {
        let vis = NSScreen.main?.visibleFrame
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: min(860, (vis?.width ?? 860) - 24), height: min(698, (vis?.height ?? 698) - 24)),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        win.titleVisibility = .hidden; win.titlebarAppearsTransparent = true; win.titlebarSeparatorStyle = .none
        win.isMovableByWindowBackground = true; win.isReleasedWhenClosed = false
        for btn in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            win.standardWindowButton(btn)?.isHidden = true
        }
        super.init(window: win)

        setupControlsOnce()
        canvas.frame = win.contentView?.bounds ?? .zero
        canvas.autoresizingMask = [.width, .height]
        win.contentView?.addSubview(canvas)
        win.center()
        updateLocalizedChrome(language: LayoutStore.shared.preferences.language)
        rebuildVintageSheet()
        NotificationCenter.default.addObserver(self, selector: #selector(globalPinchListeningChanged),
                                               name: HotKeyManager.globalPinchListeningDidChange, object: HotKeyManager.shared)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupControlsOnce() {
        chooseWallpaperButton.onClick = { [weak self] in self?.chooseWallpaper() }
        useDesktopWallpaperButton.onClick = { [weak self] in self?.useDesktopWallpaper() }
        gridColumnsStepper.range = LauncherPreferences.gridColumnsRange
        gridColumnsStepper.onChange = { [weak self] v in LayoutStore.shared.updatePreferences { $0.gridColumns = v }; self?.syncFromStore() }
        gridRowsStepper.range = LauncherPreferences.gridRowsRange
        gridRowsStepper.onChange = { [weak self] v in LayoutStore.shared.updatePreferences { $0.gridRows = v }; self?.syncFromStore() }
        launchAtLoginSwitch.onToggle = { [weak self] on in LayoutStore.shared.updatePreferences { $0.launchAtLogin = on }; self?.syncFromStore() }
        pinchSwitch.onToggle = { [weak self] on in
            guard let self, self.isSystemGestureDisabled == true else { return }
            LayoutStore.shared.updatePreferences { $0.pinchGestureEnabled = on }; self.updateGestureControls()
        }
        darkDockToggle.onClick = { [weak self] in LayoutStore.shared.updatePreferences { $0.alwaysUseDarkDockVariant.toggle() }; self?.syncFromStore() }
        gestureActionButton.onClick = { [weak self] in self?.changeSystemGesture() }
        refreshButton.onClick = { [weak self] in self?.refreshAppsClicked() }
        resetButton.onClick = { [weak self] in self?.resetLayoutClicked() }
        languagePicker.onSelectIndex = { [weak self] i in guard AppLanguage.allCases.indices.contains(i) else { return }; LayoutStore.shared.updatePreferences { $0.language = AppLanguage.allCases[i] }; self?.syncFromStore() }
        hotCornerPicker.onSelectIndex = { [weak self] i in guard HotCornerPosition.allCases.indices.contains(i) else { return }; LayoutStore.shared.updatePreferences { $0.hotCorner = HotCornerPosition.allCases[i] }; self?.syncFromStore() }
        openOnSegmented.onSelectIndex = { [weak self] i in guard OpenOnScreen.allCases.indices.contains(i) else { return }; LayoutStore.shared.updatePreferences { $0.openOnScreen = OpenOnScreen.allCases[i] }; self?.syncFromStore() }
        closeInactivePicker.onSelectIndex = { [weak self] i in guard CloseWhenInactive.allCases.indices.contains(i) else { return }; LayoutStore.shared.updatePreferences { $0.closeWhenInactive = CloseWhenInactive.allCases[i] }; self?.syncFromStore() }
        showAppIconSegmented.onSelectIndex = { [weak self] i in
            LayoutStore.shared.updatePreferences { $0.keepInDock = i != 2; $0.hideMenuBarIcon = i == 1 }; self?.syncFromStore()
        }
    }

    private func updateLocalizedChrome(language: AppLanguage) {
        displayedLanguage = language
        window?.title = L("Launcher Settings", "Launcher 设置")
        navBar.titleText = L("Settings", "设置")
        refreshButton.title = L("Refresh Apps", "刷新应用")
        resetButton.title = L("Reset Layout…", "重置布局…")
        chooseWallpaperButton.title = L("Choose…", "选择图片…")
        useDesktopWallpaperButton.title = L("Desktop", "桌面壁纸")
        languagePicker.options = [L("System", "跟随系统"), "English", "简体中文"]
        hotCornerPicker.options = HotCornerPosition.allCases.map(\.displayName)
        openOnSegmented.options = [L("Pointer", "指针屏"), L("Main", "主屏幕")]
        closeInactivePicker.options = [L("Never", "永不"), L("Immediately", "立即"), L("1 min", "1 分钟"), L("5 min", "5 分钟")]
        showAppIconSegmented.options = [L("Both", "全部"), L("Dock", "程序坞"), L("Bar", "菜单栏")]
    }

    private func rebuildVintageSheet() {
        canvas.subviews.forEach { $0.removeFromSuperview() }
        displayToggles.removeAll(); dockIconButtons.removeAll(); iconStyleButtons.removeAll()
        requestedCardArtwork = nil

        let w = max(820, canvas.bounds.width), pad: CGFloat = 18, gap: CGFloat = 16
        navBar.frame = NSRect(x: 0, y: 0, width: w, height: 44)
        navBar.autoresizingMask = [.width]
        canvas.addSubview(navBar)

        let leftW: CGFloat = floor((w - pad * 2 - gap) * 0.525)
        let rightX = pad + leftW + gap, rightW = w - rightX - pad

        buildLeftColumn(x: pad, y: 54, width: leftW)
        buildRightColumn(x: rightX, y: 54, width: rightW)
        window?.recalculateKeyViewLoop()
    }

    // MARK: - Left Column (Preview + Grid + Appearance)

    private func buildLeftColumn(x: CGFloat, y: CGFloat, width: CGFloat) {
        var curY = y
        addSectionHeader(L("Preview & Wallpaper", "预览与背景"), x: x, y: curY, width: width); curY += 20

        let pvCard = VintageGroupCard(frame: NSRect(x: x, y: curY, width: width, height: 244))
        pvCard.dividerYs = [202]
        canvas.addSubview(pvCard)

        let pvContainer = NSView(frame: NSRect(x: 10, y: 10, width: width - 20, height: 184))
        pvContainer.wantsLayer = true; pvContainer.layer?.cornerRadius = 6; pvContainer.layer?.masksToBounds = true
        pvContainer.layer?.borderWidth = 1; pvContainer.layer?.borderColor = NSColor(white: 0, alpha: 0.28).cgColor
        livePreviewView.frame = pvContainer.bounds; livePreviewView.autoresizingMask = [.width, .height]
        pvContainer.addSubview(livePreviewView); pvCard.addSubview(pvContainer)

        let bgRowY: CGFloat = 202
        pvCard.addSubview(VintageIconBadge(frame: NSRect(x: 10, y: bgRowY + 7, width: 26, height: 26), symbol: "photo.fill",
                                           top: NSColor(srgbRed: 0.36, green: 0.78, blue: 0.42, alpha: 1),
                                           bottom: NSColor(srgbRed: 0.16, green: 0.56, blue: 0.24, alpha: 1)))
        wallpaperSourceLabel.font = .boldSystemFont(ofSize: 12.5); wallpaperSourceLabel.textColor = VintageTheme.palette(for: canvas).text
        wallpaperSourceLabel.lineBreakMode = .byTruncatingTail
        wallpaperSourceLabel.frame = NSRect(x: 44, y: bgRowY + 12, width: width - 226, height: 16)
        useDesktopWallpaperButton.frame = NSRect(x: width - 178, y: bgRowY + 8, width: 80, height: 24)
        chooseWallpaperButton.frame = NSRect(x: width - 92, y: bgRowY + 8, width: 82, height: 24)
        [wallpaperSourceLabel, useDesktopWallpaperButton, chooseWallpaperButton].forEach(pvCard.addSubview)

        curY += pvCard.frame.height + 12
        addSectionHeader(L("Grid & Appearance", "网格与外观"), x: x, y: curY, width: width); curY += 20

        let appCard = VintageGroupCard(frame: NSRect(x: x, y: curY, width: width, height: 318))
        appCard.dividerYs = [38, 76, 166, 272]
        canvas.addSubview(appCard)

        addRow(to: appCard, y: 0, height: 38, title: L("Columns", "列数"),
               symbol: "rectangle.split.3x1.fill", colors: (NSColor(srgbRed: 0.35, green: 0.62, blue: 0.96, alpha: 1), NSColor(srgbRed: 0.16, green: 0.40, blue: 0.80, alpha: 1)),
               control: gridColumnsStepper, cw: 88, ch: 24)
        addRow(to: appCard, y: 38, height: 38, title: L("Rows", "行数"),
               symbol: "rectangle.split.1x2.fill", colors: (NSColor(srgbRed: 0.25, green: 0.76, blue: 0.82, alpha: 1), NSColor(srgbRed: 0.10, green: 0.52, blue: 0.62, alpha: 1)),
               control: gridRowsStepper, cw: 88, ch: 24)

        appCard.addSubview(VintageIconBadge(frame: NSRect(x: 10, y: 76 + 32, width: 26, height: 26), symbol: "sparkles",
                                            top: NSColor(srgbRed: 0.68, green: 0.45, blue: 0.96, alpha: 1),
                                            bottom: NSColor(srgbRed: 0.45, green: 0.22, blue: 0.78, alpha: 1)))
        addRowTitle(L("Icon Style", "图标样式"), in: appCard, x: 44, y: 76 + 36, width: 120)
        for (i, style) in IconStyle.allCases.enumerated() {
            let btn = VintageSpecimenCard(title: style.displayName, iconSide: 38)
            btn.frame = NSRect(x: width - 196 + CGFloat(i) * 96, y: 76 + 11, width: 88, height: 68)
            btn.onClick = { [weak self] in self?.chooseIconStyle(style) }
            iconStyleButtons[style] = btn; appCard.addSubview(btn)
        }

        addRowTitle(L("App Icon", "应用图标"), in: appCard, x: 12, y: 166 + 10, width: 120)
        for (i, style) in DockIconStyle.allCases.enumerated() {
            let btn = VintageSpecimenCard(title: style.displayName, iconSide: 32)
            btn.frame = NSRect(x: 12 + CGFloat(i) * 76, y: 166 + 32, width: 68, height: 62)
            btn.onClick = { [weak self] in LayoutStore.shared.updatePreferences { $0.dockIconStyle = style }; self?.syncFromStore() }
            dockIconButtons[style] = btn; appCard.addSubview(btn)
        }
        darkDockToggle.frame = NSRect(x: width - 122, y: 166 + 48, width: 110, height: 28)
        appCard.addSubview(darkDockToggle)

        addRow(to: appCard, y: 272, height: 44, title: L("Show In", "显示位置"),
               symbol: "menubar.dock.rectangle", colors: (NSColor(srgbRed: 0.44, green: 0.52, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.26, green: 0.32, blue: 0.40, alpha: 1)),
               control: showAppIconSegmented, cw: 192, ch: 26)
    }

    // MARK: - Right Column (Display + General + Gestures & Maintenance)

    private func buildRightColumn(x: CGFloat, y: CGFloat, width: CGFloat) {
        var curY = y
        addSectionHeader(L("Display", "显示选项"), x: x, y: curY, width: width); curY += 20

        let displayItems: [(String, WritableKeyPath<LauncherPreferences, Bool>, String, NSColor, NSColor)] = [
            (L("Dim Backdrop", "调暗背景"), \.dimBackground, "sun.max.fill", NSColor(srgbRed: 0.30, green: 0.56, blue: 0.88, alpha: 1), NSColor(srgbRed: 0.15, green: 0.36, blue: 0.70, alpha: 1)),
            (L("App Names", "应用名称"), \.showAppNames, "textformat", NSColor(srgbRed: 0.36, green: 0.66, blue: 0.96, alpha: 1), NSColor(srgbRed: 0.16, green: 0.44, blue: 0.82, alpha: 1)),
            (L("Show Dock", "显示程序坞"), \.showDock, "dock.rectangle", NSColor(srgbRed: 0.25, green: 0.72, blue: 0.78, alpha: 1), NSColor(srgbRed: 0.12, green: 0.48, blue: 0.56, alpha: 1)),
            (L("Badges", "通知角标"), \.showNotificationBadges, "app.badge.fill", NSColor(srgbRed: 0.96, green: 0.36, blue: 0.32, alpha: 1), NSColor(srgbRed: 0.78, green: 0.14, blue: 0.12, alpha: 1)),
            (L("Live Icons", "动态图标"), \.showLiveIcons, "clock.fill", NSColor(srgbRed: 0.99, green: 0.68, blue: 0.18, alpha: 1), NSColor(srgbRed: 0.86, green: 0.46, blue: 0.04, alpha: 1)),
            (L("Running Dots", "运行指示点"), \.showRunningIndicator, "smallcircle.filled.circle.fill", NSColor(srgbRed: 0.32, green: 0.80, blue: 0.40, alpha: 1), NSColor(srgbRed: 0.14, green: 0.58, blue: 0.22, alpha: 1))
        ]
        let rowH: CGFloat = 34
        let dispCard = VintageGroupCard(frame: NSRect(x: x, y: curY, width: width, height: rowH * CGFloat(displayItems.count) + 2))
        dispCard.dividerYs = (1..<displayItems.count).map { CGFloat($0) * rowH }
        canvas.addSubview(dispCard)

        for (i, item) in displayItems.enumerated() {
            let sw = VintageSwitch()
            sw.onToggle = { [weak self] on in LayoutStore.shared.updatePreferences { $0[keyPath: item.1] = on }; self?.livePreviewView.refreshPreview() }
            displayToggles[item.1] = sw
            addRow(to: dispCard, y: CGFloat(i) * rowH, height: rowH, title: item.0, symbol: item.2, colors: (item.3, item.4), control: sw, cw: 74, ch: 24)
        }

        curY += dispCard.frame.height + 10
        addSectionHeader(L("General", "通用设置"), x: x, y: curY, width: width); curY += 20

        let genCard = VintageGroupCard(frame: NSRect(x: x, y: curY, width: width, height: rowH * 5 + 2))
        genCard.dividerYs = [rowH, rowH * 2, rowH * 3, rowH * 4]
        canvas.addSubview(genCard)

        addRow(to: genCard, y: 0, height: rowH, title: L("Language", "语言"), symbol: "globe",
               colors: (NSColor(srgbRed: 0.34, green: 0.64, blue: 0.96, alpha: 1), NSColor(srgbRed: 0.14, green: 0.42, blue: 0.80, alpha: 1)),
               control: languagePicker, cw: 140, ch: 24)
        addRow(to: genCard, y: rowH, height: rowH, title: L("Open On", "打开屏幕"), symbol: "display",
               colors: (NSColor(srgbRed: 0.52, green: 0.58, blue: 0.66, alpha: 1), NSColor(srgbRed: 0.30, green: 0.35, blue: 0.42, alpha: 1)),
               control: openOnSegmented, cw: 140, ch: 24)
        addRow(to: genCard, y: rowH * 2, height: rowH, title: L("Close Inactive", "失焦时关闭"), symbol: "moon.fill",
               colors: (NSColor(srgbRed: 0.44, green: 0.40, blue: 0.86, alpha: 1), NSColor(srgbRed: 0.26, green: 0.22, blue: 0.64, alpha: 1)),
               control: closeInactivePicker, cw: 140, ch: 24)
        addRow(to: genCard, y: rowH * 3, height: rowH, title: L("Launch at Login", "登录时启动"), symbol: "power",
               colors: (NSColor(srgbRed: 0.32, green: 0.78, blue: 0.40, alpha: 1), NSColor(srgbRed: 0.14, green: 0.56, blue: 0.22, alpha: 1)),
               control: launchAtLoginSwitch, cw: 74, ch: 24)
        let versionLabel = NSTextField(labelWithString: appVersionString)
        versionLabel.font = .systemFont(ofSize: 13, weight: .regular)
        versionLabel.textColor = VintageTheme.palette(for: canvas).detail
        versionLabel.alignment = .right
        addRow(to: genCard, y: rowH * 4, height: rowH, title: L("Version", "版本"), symbol: "info.circle.fill",
               colors: (NSColor(srgbRed: 0.48, green: 0.58, blue: 0.70, alpha: 1), NSColor(srgbRed: 0.28, green: 0.36, blue: 0.48, alpha: 1)),
               control: versionLabel, cw: 140, ch: 17)

        curY += genCard.frame.height + 10
        addSectionHeader(L("Gestures & Maintenance", "手势与维护"), x: x, y: curY, width: width); curY += 20

        let gestCard = VintageGroupCard(frame: NSRect(x: x, y: curY, width: width, height: rowH * 2 + 42 + 44))
        gestCard.dividerYs = [rowH, rowH * 2, rowH * 2 + 42]
        canvas.addSubview(gestCard)

        addRow(to: gestCard, y: 0, height: rowH, title: L("Hot Corner", "触发角"), symbol: "arrow.up.left.square.fill",
               colors: (NSColor(srgbRed: 0.62, green: 0.44, blue: 0.92, alpha: 1), NSColor(srgbRed: 0.40, green: 0.22, blue: 0.72, alpha: 1)),
               control: hotCornerPicker, cw: 140, ch: 24)
        addRow(to: gestCard, y: rowH, height: rowH, title: L("Trackpad Pinch", "触控板捏合"), symbol: "hand.pinch.fill",
               colors: (NSColor(srgbRed: 0.28, green: 0.58, blue: 0.92, alpha: 1), NSColor(srgbRed: 0.14, green: 0.36, blue: 0.74, alpha: 1)),
               control: pinchSwitch, cw: 74, ch: 24)

        let stY = rowH * 2
        gestureStatusDot.wantsLayer = true; gestureStatusDot.layer?.cornerRadius = 4
        gestureStatusDot.frame = NSRect(x: 14, y: stY + 17, width: 8, height: 8)
        gestureStatusDetail.font = .systemFont(ofSize: 11.5, weight: .medium); gestureStatusDetail.textColor = VintageTheme.palette(for: canvas).muted
        gestureStatusDetail.lineBreakMode = .byTruncatingTail
        gestureStatusDetail.frame = NSRect(x: 28, y: stY + 13, width: width - 178, height: 16)
        gestureActionButton.frame = NSRect(x: width - 144, y: stY + 9, width: 132, height: 24)
        [gestureStatusDot, gestureStatusDetail, gestureActionButton].forEach(gestCard.addSubview)

        let actY = stY + 42, halfW = floor((width - 30) / 2)
        refreshButton.frame = NSRect(x: 10, y: actY + 9, width: halfW, height: 26)
        resetButton.frame = NSRect(x: 20 + halfW, y: actY + 9, width: width - 30 - halfW, height: 26)
        gestCard.addSubview(refreshButton); gestCard.addSubview(resetButton)

        let totalW = max(820, canvas.bounds.width)
        canvas.footerRect = NSRect(x: 18, y: max(668, gestCard.frame.maxY) + 6, width: totalW - 36, height: 16)
    }

    private func addSectionHeader(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat) {
        canvas.addSubview(VintageSectionHeader(frame: NSRect(x: x, y: y, width: width, height: 18), text: text))
    }

    private func addRowTitle(_ title: String, in parent: NSView, x: CGFloat, y: CGFloat, width: CGFloat) {
        let l = NSTextField(labelWithString: title)
        l.font = .boldSystemFont(ofSize: 13); l.textColor = VintageTheme.palette(for: canvas).text
        l.lineBreakMode = .byTruncatingTail; l.frame = NSRect(x: x, y: y, width: width, height: 17)
        parent.addSubview(l)
    }

    private func addRow(to card: NSView, y: CGFloat, height: CGFloat, title: String, symbol: String,
                        colors: (NSColor, NSColor), control: NSView, cw: CGFloat, ch: CGFloat) {
        let w = card.bounds.width
        card.addSubview(VintageIconBadge(frame: NSRect(x: 10, y: y + floor((height - 26) / 2), width: 26, height: 26),
                                         symbol: symbol, top: colors.0, bottom: colors.1))
        control.frame = NSRect(x: w - cw - 12, y: y + floor((height - ch) / 2), width: cw, height: ch)
        control.setAccessibilityLabel(title)
        addRowTitle(title, in: card, x: 44, y: y + floor((height - 17) / 2), width: control.frame.minX - 52)
        card.addSubview(control)
    }

    // MARK: - Gestures & State Sync

    private func checkSystemGesture() {
        guard !isCheckingGesture, !isChangingGesture else { return }
        isCheckingGesture = true; updateGestureControls()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let off = HotKeyManager.isSystemLaunchpadGestureDisabled()
            DispatchQueue.main.async { self?.isSystemGestureDisabled = off; self?.isCheckingGesture = false; self?.updateGestureControls() }
        }
    }

    private func updateGestureControls() {
        let dockOff = isSystemGestureDisabled == true, wants = LayoutStore.shared.preferences.pinchGestureEnabled
        let busy = isCheckingGesture || isChangingGesture
        pinchSwitch.isEnabled = dockOff && !busy; pinchSwitch.isOn = dockOff && wants
        gestureActionButton.isEnabled = isSystemGestureDisabled != nil && !busy
        gestureActionButton.title = dockOff ? L("Restore System Gesture", "恢复系统手势") : L("Turn Off System Gesture", "关闭系统手势")

        let (text, color): (String, NSColor) = isChangingGesture ? (L("Updating…", "正在更新…"), .systemGray)
            : (isCheckingGesture || isSystemGestureDisabled == nil) ? (L("Checking…", "正在检查…"), .systemGray)
            : gestureChangeFailed ? (L("Failed — Retry", "更新失败，请重试"), .systemOrange)
            : !dockOff ? (L("Turn off system gesture first", "需先关闭系统手势"), .systemOrange)
            : !wants ? (L("Pinch: Off", "捏合手势：已关闭"), .systemGray)
            : HotKeyManager.shared.isGlobalPinchListening ? (L("Pinch: Ready", "捏合手势：已就绪"), .systemGreen)
            : (L("Pinch: Unavailable", "捏合手势：不可用"), .systemOrange)
        gestureStatusDetail.stringValue = text
        gestureStatusDot.layer?.backgroundColor = color.cgColor
    }

    @objc private func globalPinchListeningChanged() { DispatchQueue.main.async { [weak self] in self?.updateGestureControls() } }

    private func changeSystemGesture() {
        guard let disabled = isSystemGestureDisabled, !isCheckingGesture, !isChangingGesture else { return }
        isChangingGesture = true; gestureChangeFailed = false; updateGestureControls()
        HotKeyManager.setSystemLaunchpadGesture(disabled: !disabled) { [weak self] ok in
            guard let self else { return }
            self.isChangingGesture = false; self.gestureChangeFailed = !ok
            if ok {
                self.isSystemGestureDisabled = !disabled
                LayoutStore.shared.updatePreferences { $0.pinchGestureEnabled = !disabled }
                self.updateGestureControls()
            } else { self.checkSystemGesture() }
        }
    }

    func syncFromStore(deferPreview: Bool = false) {
        let prefs = LayoutStore.shared.preferences
        if displayedLanguage != prefs.language { updateLocalizedChrome(language: prefs.language); rebuildVintageSheet() }
        if let i = AppLanguage.allCases.firstIndex(of: prefs.language) { languagePicker.selectedIndex = i }
        gridColumnsStepper.value = prefs.clampedGridColumns; gridRowsStepper.value = prefs.clampedGridRows
        launchAtLoginSwitch.isOn = prefs.launchAtLogin
        darkDockToggle.title = prefs.alwaysUseDarkDockVariant ? L("Dark: On", "深色：开") : L("Dark: Off", "深色：关")
        if !hasCheckedSystemGesture { hasCheckedSystemGesture = true; checkSystemGesture() } else { updateGestureControls() }
        if let i = HotCornerPosition.allCases.firstIndex(of: prefs.hotCorner) { hotCornerPicker.selectedIndex = i }
        if let i = OpenOnScreen.allCases.firstIndex(of: prefs.openOnScreen) { openOnSegmented.selectedIndex = i }
        if let i = CloseWhenInactive.allCases.firstIndex(of: prefs.closeWhenInactive) { closeInactivePicker.selectedIndex = i }
        showAppIconSegmented.selectedIndex = prefs.keepInDock ? (prefs.hideMenuBarIcon ? 1 : 0) : 2

        for (style, btn) in dockIconButtons { btn.update(selected: style == prefs.dockIconStyle, updateImage: false) }
        for (style, btn) in iconStyleButtons { btn.update(selected: style == prefs.iconStyle, updateImage: false) }
        for (kp, toggle) in displayToggles { toggle.isOn = prefs[keyPath: kp] }
        updateFooterSummary()
        updateWallpaperControls(refreshPreviewBackground: false)
        if deferPreview {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.livePreviewView.refreshPreview()
                self.renderCardArtwork(darkDock: LayoutStore.shared.preferences.alwaysUseDarkDockVariant)
            }
        } else {
            livePreviewView.refreshPreview()
            renderCardArtwork(darkDock: prefs.alwaysUseDarkDockVariant)
        }
    }

    private func renderCardArtwork(darkDock: Bool) {
        let apps = LayoutStore.shared.allInstalledApps
        let sample = apps.first { $0.bundleIdentifier == "com.apple.weather" }
            ?? apps.first { $0.bundleIdentifier == "com.apple.Safari" }
            ?? apps.first
        let request = CardArtwork(sample: sample, scale: window?.backingScaleFactor ?? 2, darkDock: darkDock)
        guard request != requestedCardArtwork else { return }
        requestedCardArtwork = request
        cardRenderQueue.async { [weak self] in
            let renderer = IconRenderer.shared
            let styles = IconStyle.allCases.map { style in
                (style, request.sample.map { renderer.icon(for: $0, style: style, liveEnabled: false, pointSize: 38, scale: request.scale) })
            }
            let docks = DockIconStyle.allCases.map { style in
                (style, renderer.renderDockIcon(style: style, darkVariant: request.darkDock, size: 48))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requestedCardArtwork == request else { return }
                let prefs = LayoutStore.shared.preferences
                for (style, image) in styles { self.iconStyleButtons[style]?.update(selected: style == prefs.iconStyle, image: image) }
                for (style, image) in docks { self.dockIconButtons[style]?.update(selected: style == prefs.dockIconStyle, image: image) }
            }
        }
    }

    private var appVersionString: String {
        let info = Bundle.main.infoDictionary
        let short = (info?["CFBundleShortVersionString"] as? String) ?? "1.0"
        let build = (info?["CFBundleVersion"] as? String) ?? ""
        return build.isEmpty ? "v\(short)" : "v\(short) (\(build))"
    }

    private func updateFooterSummary() {
        let apps = LayoutStore.shared.allInstalledApps.count
        let pages = LayoutStore.shared.layout.pages.count
        let prefs = LayoutStore.shared.preferences
        let spec = "\(prefs.clampedGridColumns)×\(prefs.clampedGridRows)"
        canvas.footerText = L("Launcher \(appVersionString)  ·  \(apps) Apps  ·  \(pages) Pages  ·  Grid \(spec)",
                              "Launcher \(appVersionString)  ·  \(apps) 个应用  ·  \(pages) 页  ·  \(spec) 网格")
    }

    // MARK: - Actions

    private func updateWallpaperControls(refreshPreviewBackground: Bool = true) {
        let custom = LayoutStore.shared.preferences.customWallpaperFilename != nil
        wallpaperSourceLabel.stringValue = custom ? L("Custom Image", "自定义图片") : L("Current Desktop", "当前桌面")
        chooseWallpaperButton.isEnabled = !isImportingWallpaper
        useDesktopWallpaperButton.isEnabled = custom && !isImportingWallpaper
        if refreshPreviewBackground { livePreviewView.refreshBackground() }
    }

    private func chooseWallpaper() {
        guard let window, !isImportingWallpaper else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]; panel.canChooseDirectories = false; panel.prompt = L("Choose", "选择")
        panel.beginSheetModal(for: window) { [weak self] res in
            guard let self, res == .OK, let url = panel.url else { return }
            self.isImportingWallpaper = true; self.updateWallpaperControls()
            LayoutStore.shared.importWallpaper(from: url) { [weak self] result in
                guard let self else { return }
                self.isImportingWallpaper = false; self.updateWallpaperControls()
                if case .failure = result { self.showError(L("Couldn’t import this image.", "无法导入这张图片。")) }
            }
        }
    }

    private func useDesktopWallpaper() {
        do { try LayoutStore.shared.useDesktopWallpaper(); updateWallpaperControls() }
        catch { showError(L("Couldn’t switch to the desktop wallpaper.", "无法切换到桌面壁纸。")) }
    }

    private func showError(_ msg: String) {
        guard let window, window.isVisible else { return }
        let a = NSAlert(); a.messageText = msg; a.alertStyle = .warning; a.addButton(withTitle: L("OK", "好")); a.beginSheetModal(for: window)
    }

    private func chooseIconStyle(_ style: IconStyle) {
        guard LayoutStore.shared.preferences.iconStyle != style else { return }
        LayoutStore.shared.updatePreferences { $0.iconStyle = style }; syncFromStore()
    }

    private func refreshAppsClicked() {
        IconRenderer.shared.clearCache(); LayoutStore.shared.refreshInstalledApps()
        updateFooterSummary()
        livePreviewView.refreshPreview(forceIcons: true)
    }

    private func resetLayoutClicked() {
        let a = NSAlert()
        a.messageText = L("Reset Home Screen Layout?", "要重置主屏幕布局吗？")
        a.informativeText = L("All pages and folders will be restored to default. You can still Undo with ⌘Z.", "所有页面和文件夹都将恢复为默认布局。你可以按 ⌘Z 撤销。")
        a.addButton(withTitle: L("Reset", "重置")); a.addButton(withTitle: L("Cancel", "取消"))
        if a.runModal() == .alertFirstButtonReturn {
            LayoutStore.shared.resetLayout()
            updateFooterSummary()
            livePreviewView.refreshPreview(forceIcons: true)
        }
    }
}
