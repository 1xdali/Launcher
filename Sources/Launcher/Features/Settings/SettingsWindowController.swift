import AppKit
import QuartzCore
import UniformTypeIdentifiers

final class SettingsWindowController: NSWindowController {
    private struct CardArtwork: Equatable {
        let sample: AppItem?
        let scale: CGFloat
        let darkDock: Bool
    }

    private let backdropEffect = NSVisualEffectView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let scaleTagLabel = NSTextField(labelWithString: "")
    private let sheetSurface = SettingsSheetSurface()
    private let sheetContainer = SettingsFlippedView()
    private let previewFrame = SettingsPreviewFrameView()
    private let livePreviewView = LaunchpadLivePreviewView()
    private let titleBlock = SettingsTitleBlockView()

    private var displayedLanguage: AppLanguage?
    private var requestedCardArtwork: CardArtwork?
    private let cardRenderQueue = DispatchQueue(label: "Launcher.settingsCards", qos: .userInitiated)
    private var hasCheckedSystemGesture = false

    private let gridColumnsStepper = SettingsBlueprintStepper()
    private let gridRowsStepper = SettingsBlueprintStepper()
    private var previewHeader: SettingsBlueprintHeader?
    private let launchAtLoginSwitch = SettingsBlueprintSwitch()
    private let darkDockToggle = SettingsPillButton(frame: .zero, title: "")
    private let wallpaperSourceLabel = NSTextField(labelWithString: "")
    private let useDesktopWallpaperButton = SettingsPillButton(frame: .zero, title: "")
    private let chooseWallpaperButton = SettingsPillButton(frame: .zero, title: "")
    private var isImportingWallpaper = false

    private let languagePicker = SettingsPopUpButton()
    private let hotCornerPicker = SettingsPopUpButton()
    private let openOnSegmented = SettingsSegmentedControl()
    private let closeInactivePicker = SettingsPopUpButton()
    private let showAppIconSegmented = SettingsSegmentedControl()

    private let pinchSwitch = SettingsBlueprintSwitch()
    private let gestureStatusDot = NSView()
    private let gestureStatusDetail = NSTextField(labelWithString: "")
    private let gestureActionButton = SettingsPillButton(frame: .zero, title: "")
    private var isSystemGestureDisabled: Bool?
    private var isCheckingGesture = false
    private var isChangingGesture = false
    private var gestureChangeFailed = false

    private var displayToggles: [WritableKeyPath<LauncherPreferences, Bool>: SettingsIconTogglePill] = [:]
    private var dockIconButtons: [DockIconStyle: SettingsSpecimenCard] = [:]
    private var iconStyleButtons: [IconStyle: SettingsSpecimenCard] = [:]

    init() {
        let vis = NSScreen.main?.visibleFrame
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: min(880, (vis?.width ?? 880) - 24), height: min(640, (vis?.height ?? 640) - 24)),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        win.titleVisibility = .hidden; win.titlebarAppearsTransparent = true; win.titlebarSeparatorStyle = .none
        win.isOpaque = false; win.backgroundColor = .clear; win.isMovableByWindowBackground = true; win.isReleasedWhenClosed = false
        super.init(window: win)

        setupControlsOnce()
        setupShell()
        win.center()
        updateLocalizedChrome(language: LayoutStore.shared.preferences.language)
        rebuildBlueprintSheet()
        NotificationCenter.default.addObserver(self, selector: #selector(globalPinchListeningChanged), name: HotKeyManager.globalPinchListeningDidChange, object: HotKeyManager.shared)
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
        titleBlock.refreshButton.onClick = { [weak self] in self?.refreshAppsClicked() }
        titleBlock.resetButton.onClick = { [weak self] in self?.resetLayoutClicked() }
        languagePicker.onSelectIndex = { [weak self] i in guard AppLanguage.allCases.indices.contains(i) else { return }; LayoutStore.shared.updatePreferences { $0.language = AppLanguage.allCases[i] }; self?.syncFromStore() }
        hotCornerPicker.onSelectIndex = { [weak self] i in guard HotCornerPosition.allCases.indices.contains(i) else { return }; LayoutStore.shared.updatePreferences { $0.hotCorner = HotCornerPosition.allCases[i] }; self?.syncFromStore() }
        openOnSegmented.onSelectIndex = { [weak self] i in guard OpenOnScreen.allCases.indices.contains(i) else { return }; LayoutStore.shared.updatePreferences { $0.openOnScreen = OpenOnScreen.allCases[i] }; self?.syncFromStore() }
        closeInactivePicker.onSelectIndex = { [weak self] i in guard CloseWhenInactive.allCases.indices.contains(i) else { return }; LayoutStore.shared.updatePreferences { $0.closeWhenInactive = CloseWhenInactive.allCases[i] }; self?.syncFromStore() }
        showAppIconSegmented.onSelectIndex = { [weak self] i in
            LayoutStore.shared.updatePreferences { $0.keepInDock = i != 2; $0.hideMenuBarIcon = i == 1 }
            self?.syncFromStore()
        }
    }

    private func setupShell() {
        guard let root = window?.contentView else { return }
        backdropEffect.frame = root.bounds; backdropEffect.autoresizingMask = [.width, .height]
        backdropEffect.blendingMode = .behindWindow; backdropEffect.material = .underWindowBackground; backdropEffect.state = .active
        root.addSubview(backdropEffect)
        sheetSurface.frame = root.bounds; sheetSurface.autoresizingMask = [.width, .height]; root.addSubview(sheetSurface)

        titleLabel.font = SettingsDesign.mono(11, weight: .semibold); titleLabel.textColor = .labelColor; titleLabel.alignment = .center
        scaleTagLabel.font = SettingsDesign.mono(9.5, weight: .medium); scaleTagLabel.textColor = .secondaryLabelColor; scaleTagLabel.alignment = .right
        sheetSurface.addSubview(titleLabel); sheetSurface.addSubview(scaleTagLabel); sheetSurface.addSubview(sheetContainer)
        previewFrame.addSubview(livePreviewView); livePreviewView.autoresizingMask = [.width, .height]
        sheetSurface.onLayout = { [weak self] in self?.layoutShell() }
        layoutShell()
    }

    private func layoutShell() {
        let b = sheetSurface.bounds; guard b.width > 400, b.height > 300 else { return }
        let m = BlueprintSheetMetrics(bounds: b)
        titleLabel.frame = NSRect(x: 110, y: 9, width: b.width - 220, height: 16)
        scaleTagLabel.frame = NSRect(x: b.width - 178, y: 10, width: 160, height: 15)
        sheetContainer.frame = m.sheetRect; previewFrame.frame = m.previewRect; livePreviewView.frame = previewFrame.bounds
    }

    private func updateLocalizedChrome(language: AppLanguage) {
        displayedLanguage = language
        window?.title = L("Launcher Settings", "Launcher 设置")
        titleLabel.stringValue = L("LAUNCHER — CONFIGURATION DRAWING", "LAUNCHER — 设置工程图")
        scaleTagLabel.stringValue = L("UNIT: PT · SCALE 1:1", "单位：PT · 比例 1:1")
        sheetSurface.footerLeftText = L("LAUNCHER PREFERENCES  |  SPECIFICATION SHEET", "LAUNCHER 偏好设置  |  技术规格图纸")
        sheetSurface.footerRightText = L("Launcher Settings  |  1", "Launcher 设置  |  1")
        titleBlock.refreshButton.title = L("Refresh Apps", "刷新应用")
        titleBlock.resetButton.title = L("Reset…", "重置…")
        chooseWallpaperButton.title = L("Choose Image…", "选择图片…")
        useDesktopWallpaperButton.title = L("Use Desktop", "使用桌面壁纸")
        languagePicker.options = [L("System", "跟随系统"), "English", "简体中文"]
        hotCornerPicker.options = HotCornerPosition.allCases.map(\.displayName)
        openOnSegmented.options = [L("Pointer", "指针屏"), L("Main", "主屏幕")]
        closeInactivePicker.options = [L("Never", "永不"), L("Immediately", "立即"), L("1 min", "1 分钟"), L("5 min", "5 分钟")]
        showAppIconSegmented.options = [L("Both", "全部"), L("Dock", "程序坞"), L("Bar", "菜单栏")]
    }

    private func rebuildBlueprintSheet() {
        sheetContainer.subviews.forEach { $0.removeFromSuperview() }
        displayToggles.removeAll(); dockIconButtons.removeAll(); iconStyleButtons.removeAll()
        requestedCardArtwork = nil
        layoutShell(); sheetContainer.addSubview(previewFrame)
        buildBlueprintSections()
        window?.recalculateKeyViewLoop()
    }

    // MARK: - CAD Blueprint Sections

    private func buildBlueprintSections() {
        let m = BlueprintSheetMetrics(bounds: sheetSurface.bounds), s = m.sheetRect, pad: CGFloat = 14
        let leftW = m.splitX - pad * 2, prefs = LayoutStore.shared.preferences
        let gridSpec = "\(prefs.clampedGridColumns)×\(prefs.clampedGridRows)"

        let pvHeader = SettingsBlueprintHeader(frame: NSRect(x: pad, y: 10, width: leftW, height: 18), tag: "01",
                                               title: L("LIVE PREVIEW — ELEVATION", "实时预览 — 正视图"),
                                               subtitle: L("GRID \(gridSpec) · WYSIWYG", "\(gridSpec) 网格 · 所见即所得"))
        previewHeader = pvHeader; sheetContainer.addSubview(pvHeader)

        let bgY = m.previewRect.maxY + 8, btnW: CGFloat = 104, chooseX = pad + leftW - btnW, deskX = chooseX - btnW - 6
        wallpaperSourceLabel.font = SettingsDesign.ui(11.5, weight: .medium); wallpaperSourceLabel.lineBreakMode = .byTruncatingTail
        wallpaperSourceLabel.frame = NSRect(x: pad, y: bgY + 4, width: deskX - pad - 8, height: 16)
        useDesktopWallpaperButton.frame = NSRect(x: deskX, y: bgY, width: btnW, height: 23)
        chooseWallpaperButton.frame = NSRect(x: chooseX, y: bgY, width: btnW, height: 23)
        [wallpaperSourceLabel, useDesktopWallpaperButton, chooseWallpaperButton].forEach { sheetContainer.addSubview($0) }

        buildDisplayFlags(x: pad, y: bgY + 30, width: leftW)
        buildDetailA(x: 0, y: m.leftSplitY, width: m.detailASplitX, height: s.height - m.leftSplitY)
        buildDetailB(x: m.detailASplitX, y: m.leftSplitY, width: m.splitX - m.detailASplitX)
        buildDetailC(x: m.splitX, y: 0, width: s.width - m.splitX)
        buildDetailD(x: m.splitX, y: m.rightSplitY1, width: s.width - m.splitX, height: m.rightSplitY2 - m.rightSplitY1)
        titleBlock.frame = NSRect(x: m.splitX + 1, y: m.rightSplitY2 + 1, width: s.width - m.splitX - 2, height: s.height - m.rightSplitY2 - 2)
        sheetContainer.addSubview(titleBlock)
    }

    private func addMicroLabel(_ text: String, frame: NSRect, align: NSTextAlignment = .left) {
        let l = NSTextField(labelWithString: text)
        l.font = SettingsDesign.mono(8.5, weight: .semibold); l.textColor = .secondaryLabelColor; l.alignment = align; l.frame = frame
        sheetContainer.addSubview(l)
    }

    private func buildDisplayFlags(x: CGFloat, y: CGFloat, width: CGFloat) {
        let sw: CGFloat = 74, rX = x + width - sw, cX = rX - 48 - sw
        addMicroLabel(L("NOTES (DISPLAY FLAGS):", "注记（显示开关）："), frame: NSRect(x: x, y: y + 4, width: max(120, cX - 46 - x), height: 13))
        addMicroLabel(L("COLS", "列数"), frame: NSRect(x: cX - 43, y: y + 4, width: 38, height: 13), align: .right)
        gridColumnsStepper.frame = NSRect(x: cX, y: y, width: sw, height: 20); gridColumnsStepper.setAccessibilityLabel(L("Columns", "列数"))
        addMicroLabel(L("ROWS", "行数"), frame: NSRect(x: rX - 43, y: y + 4, width: 38, height: 13), align: .right)
        gridRowsStepper.frame = NSRect(x: rX, y: y, width: sw, height: 20); gridRowsStepper.setAccessibilityLabel(L("Rows", "行数"))
        sheetContainer.addSubview(gridColumnsStepper); sheetContainer.addSubview(gridRowsStepper)

        let flags: [(String, WritableKeyPath<LauncherPreferences, Bool>)] = [
            (L("Dim backdrop", "调暗背景"), \.dimBackground), (L("App names", "应用名称"), \.showAppNames),
            (L("Show Dock", "显示程序坞"), \.showDock), (L("Badges", "通知角标"), \.showNotificationBadges),
            (L("Live icons", "动态图标"), \.showLiveIcons), (L("Running dots", "运行指示点"), \.showRunningIndicator)
        ]
        let cellW = floor((width - 12) / 3)
        for (i, (title, kp)) in flags.enumerated() {
            let btn = SettingsIconTogglePill(index: i + 1, title: title)
            btn.frame = NSRect(x: x + CGFloat(i % 3) * (cellW + 6), y: y + 26 + CGFloat(i / 3) * 35, width: cellW, height: 29)
            btn.onToggle = { [weak self] on in LayoutStore.shared.updatePreferences { $0[keyPath: kp] = on }; self?.livePreviewView.refreshPreview() }
            sheetContainer.addSubview(btn); displayToggles[kp] = btn
        }
    }

    private func buildDetailA(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        let pad: CGFloat = 14, iw = width - pad * 2, cw = floor((iw - 10) / 2)
        sheetContainer.addSubview(SettingsBlueprintHeader(frame: NSRect(x: x + pad, y: y + 12, width: iw, height: 18), tag: "A", title: L("ICON STYLE", "图标样式")))
        for (i, style) in IconStyle.allCases.enumerated() {
            let btn = SettingsSpecimenCard(title: style.displayName, iconSide: 38, stripH: 23, showCrosshair: true, prefixSelected: true)
            btn.frame = NSRect(x: x + pad + CGFloat(i) * (cw + 10), y: y + 42, width: cw, height: 112)
            btn.onClick = { [weak self] in self?.chooseIconStyle(style) }
            iconStyleButtons[style] = btn; sheetContainer.addSubview(btn)
        }
        addMicroLabel(L("DETAIL A · COREGRAPHICS 2X", "详图 A · COREGRAPHICS 2X"), frame: NSRect(x: x + pad, y: y + height - 28, width: iw, height: 14), align: .center)
    }

    private func buildDetailB(x: CGFloat, y: CGFloat, width: CGFloat) {
        let pad: CGFloat = 14, iw = width - pad * 2
        sheetContainer.addSubview(SettingsBlueprintHeader(frame: NSRect(x: x + pad, y: y + 12, width: iw, height: 18), tag: "B", title: L("LAUNCHER ICON", "Launcher 图标")))
        for (i, style) in DockIconStyle.allCases.enumerated() {
            let btn = SettingsSpecimenCard(title: style.displayName, iconSide: 28, stripH: 16)
            btn.frame = NSRect(x: x + pad + CGFloat(i) * 58, y: y + 42, width: 52, height: 56)
            btn.onClick = { [weak self] in LayoutStore.shared.updatePreferences { $0.dockIconStyle = style }; self?.syncFromStore() }
            dockIconButtons[style] = btn; sheetContainer.addSubview(btn)
        }
        let rx = x + pad + 178, rw = max(72, x + width - pad - rx)
        addMicroLabel(L("VARIANT", "图标色调"), frame: NSRect(x: rx, y: y + 42, width: rw, height: 12))
        darkDockToggle.frame = NSRect(x: rx, y: y + 60, width: rw, height: 38); sheetContainer.addSubview(darkDockToggle)
        sheetContainer.addSubview(SettingsDivider(frame: NSRect(x: x + pad, y: y + 114, width: iw, height: 1)))
        addMicroLabel(L("PRESENCE / SHOW IN", "显示位置"), frame: NSRect(x: x + pad, y: y + 128, width: iw, height: 13))
        showAppIconSegmented.frame = NSRect(x: x + pad, y: y + 146, width: iw, height: 28)
        showAppIconSegmented.setAccessibilityLabel(L("Show in", "显示位置")); sheetContainer.addSubview(showAppIconSegmented)
    }

    private func buildDetailC(x: CGFloat, y: CGFloat, width: CGFloat) {
        let pad: CGFloat = 14, iw = width - pad * 2
        sheetContainer.addSubview(SettingsBlueprintHeader(frame: NSRect(x: x + pad, y: y + 10, width: iw, height: 18), tag: "C", title: L("GENERAL", "通用设置"), subtitle: L("BEHAVIOR", "行为规范")))
        let rows: [(String, NSView, CGFloat, CGFloat)] = [
            (L("Language", "语言"), languagePicker, 136, 24), (L("Open on", "打开屏幕"), openOnSegmented, 136, 24),
            (L("Close when inactive", "失焦时关闭"), closeInactivePicker, 136, 24), (L("Launch at login", "登录时启动"), launchAtLoginSwitch, 68, 22)
        ]
        for (i, r) in rows.enumerated() { addTabularRow(r.0, x: x + pad, y: y + 38 + CGFloat(i) * 41, width: iw, rowH: 41, control: r.1, cw: r.2, ch: r.3, divider: i > 0) }
    }

    private func buildDetailD(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        let pad: CGFloat = 14, iw = width - pad * 2
        sheetContainer.addSubview(SettingsBlueprintHeader(frame: NSRect(x: x + pad, y: y + 10, width: iw, height: 18), tag: "D", title: L("GESTURES", "手势与触发"), subtitle: L("INPUT", "输入控制")))
        addTabularRow(L("Hot corner", "触发角"), x: x + pad, y: y + 36, width: iw, rowH: 40, control: hotCornerPicker, cw: 136, ch: 24, divider: false)
        addTabularRow(L("Trackpad pinch", "触控板捏合"), x: x + pad, y: y + 76, width: iw, rowH: 40, control: pinchSwitch, cw: 68, ch: 22, divider: true)

        let boxY = y + 124, boxH = max(56, (y + height) - boxY - 12)
        let box = SettingsInsetBox(frame: NSRect(x: x + pad, y: boxY, width: iw, height: boxH)); sheetContainer.addSubview(box)
        gestureStatusDot.wantsLayer = true; gestureStatusDot.frame = NSRect(x: 10, y: 11, width: 7, height: 7)
        gestureStatusDetail.font = SettingsDesign.mono(9.5, weight: .semibold); gestureStatusDetail.textColor = .secondaryLabelColor
        gestureStatusDetail.lineBreakMode = .byTruncatingTail; gestureStatusDetail.frame = NSRect(x: 24, y: 8, width: iw - 34, height: 14)
        gestureActionButton.frame = NSRect(x: 10, y: boxH - 32, width: iw - 20, height: 24)
        [gestureStatusDot, gestureStatusDetail, gestureActionButton].forEach { box.addSubview($0) }
    }

    private func addTabularRow(_ title: String, x: CGFloat, y: CGFloat, width: CGFloat, rowH: CGFloat, control: NSView, cw: CGFloat, ch: CGFloat, divider: Bool) {
        if divider { sheetContainer.addSubview(SettingsDivider(frame: NSRect(x: x, y: y, width: width, height: 1))) }
        control.frame = NSRect(x: x + width - cw, y: y + floor((rowH - ch) / 2), width: cw, height: ch); control.setAccessibilityLabel(title)
        let label = NSTextField(labelWithString: title)
        label.font = SettingsDesign.ui(11.5, weight: .medium); label.textColor = .labelColor; label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: x, y: y + floor((rowH - 16) / 2), width: control.frame.minX - x - 10, height: 16)
        sheetContainer.addSubview(control); sheetContainer.addSubview(label)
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
        let p = SettingsDesign.palette(for: sheetSurface)
        let dockOff = isSystemGestureDisabled == true, wants = LayoutStore.shared.preferences.pinchGestureEnabled, busy = isCheckingGesture || isChangingGesture
        pinchSwitch.isEnabled = dockOff && !busy; pinchSwitch.isOn = dockOff && wants
        gestureActionButton.isEnabled = isSystemGestureDisabled != nil && !busy
        gestureActionButton.title = dockOff ? L("Restore System Gesture", "恢复系统手势") : L("Turn Off System Gesture", "关闭系统手势")

        let (text, color): (String, NSColor) = isChangingGesture ? (L("STATUS: UPDATING…", "状态：正在更新…"), p.dim)
            : (isCheckingGesture || isSystemGestureDisabled == nil) ? (L("STATUS: CHECKING…", "状态：正在检查…"), p.dim)
            : gestureChangeFailed ? (L("STATUS: FAILED — RETRY", "状态：更新失败，请重试"), p.amber)
            : !dockOff ? (L("DISABLE SYSTEM GESTURE FIRST", "需先关闭系统手势"), p.amber)
            : !wants ? (L("STATUS: OFF", "状态：已关闭"), p.hairline)
            : HotKeyManager.shared.isGlobalPinchListening ? (L("STATUS: ACTIVE", "状态：已就绪"), p.green)
            : (L("STATUS: UNAVAILABLE", "状态：不可用"), p.amber)
        gestureStatusDetail.stringValue = text; gestureStatusDot.layer?.backgroundColor = color.cgColor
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

    func syncFromStore() {
        let prefs = LayoutStore.shared.preferences
        if displayedLanguage != prefs.language { updateLocalizedChrome(language: prefs.language); rebuildBlueprintSheet() }
        if let i = AppLanguage.allCases.firstIndex(of: prefs.language) { languagePicker.selectedIndex = i }
        gridColumnsStepper.value = prefs.clampedGridColumns; gridRowsStepper.value = prefs.clampedGridRows
        let spec = "\(prefs.clampedGridColumns)×\(prefs.clampedGridRows)"
        previewHeader?.subtitleText = L("GRID \(spec) · WYSIWYG", "\(spec) 网格 · 所见即所得")
        titleBlock.gridSpec = spec
        launchAtLoginSwitch.isOn = prefs.launchAtLogin
        darkDockToggle.title = prefs.alwaysUseDarkDockVariant ? L("Dark: On", "深色：开") : L("Dark: Off", "深色：关")
        if !hasCheckedSystemGesture { hasCheckedSystemGesture = true; checkSystemGesture() } else { updateGestureControls() }
        if let i = HotCornerPosition.allCases.firstIndex(of: prefs.hotCorner) { hotCornerPicker.selectedIndex = i }
        if let i = OpenOnScreen.allCases.firstIndex(of: prefs.openOnScreen) { openOnSegmented.selectedIndex = i }
        if let i = CloseWhenInactive.allCases.firstIndex(of: prefs.closeWhenInactive) { closeInactivePicker.selectedIndex = i }
        showAppIconSegmented.selectedIndex = prefs.keepInDock ? (prefs.hideMenuBarIcon ? 1 : 0) : 2

        for (style, btn) in dockIconButtons {
            btn.update(selected: style == prefs.dockIconStyle, updateImage: false)
        }
        for (style, btn) in iconStyleButtons {
            btn.update(selected: style == prefs.iconStyle, updateImage: false)
        }
        for (kp, toggle) in displayToggles { toggle.isOn = prefs[keyPath: kp] }
        titleBlock.appCount = LayoutStore.shared.allInstalledApps.count
        titleBlock.pageCount = LayoutStore.shared.layout.pages.count
        updateWallpaperControls()
        livePreviewView.refreshPreview()
        renderCardArtwork(darkDock: prefs.alwaysUseDarkDockVariant)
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
                (style, request.sample.map { renderer.icon(for: $0, style: style, liveEnabled: false,
                                                           pointSize: 38, scale: request.scale) })
            }
            let docks = DockIconStyle.allCases.map { style in
                (style, renderer.renderDockIcon(style: style, darkVariant: request.darkDock, size: 48))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requestedCardArtwork == request else { return }
                let prefs = LayoutStore.shared.preferences
                for (style, image) in styles {
                    self.iconStyleButtons[style]?.update(selected: style == prefs.iconStyle, image: image)
                }
                for (style, image) in docks {
                    self.dockIconButtons[style]?.update(selected: style == prefs.dockIconStyle, image: image)
                }
            }
        }
    }

    // MARK: - Actions

    private func updateWallpaperControls() {
        let custom = LayoutStore.shared.preferences.customWallpaperFilename != nil
        wallpaperSourceLabel.stringValue = custom ? L("Background · Custom Image", "背景 · 自定义图片") : L("Background · Current Desktop", "背景 · 当前桌面")
        chooseWallpaperButton.isEnabled = !isImportingWallpaper
        useDesktopWallpaperButton.isEnabled = custom && !isImportingWallpaper
        livePreviewView.refreshBackground()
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
        titleBlock.appCount = LayoutStore.shared.allInstalledApps.count; titleBlock.pageCount = LayoutStore.shared.layout.pages.count
        livePreviewView.refreshPreview(forceIcons: true)
    }

    private func resetLayoutClicked() {
        let a = NSAlert()
        a.messageText = L("Reset Home Screen Layout?", "要重置主屏幕布局吗？")
        a.informativeText = L("All pages and folders will be restored to default. You can still Undo with ⌘Z.", "所有页面和文件夹都将恢复为默认布局。你可以按 ⌘Z 撤销。")
        a.addButton(withTitle: L("Reset", "重置")); a.addButton(withTitle: L("Cancel", "取消"))
        if a.runModal() == .alertFirstButtonReturn {
            LayoutStore.shared.resetLayout()
            titleBlock.pageCount = LayoutStore.shared.layout.pages.count
            livePreviewView.refreshPreview(forceIcons: true)
        }
    }
}
