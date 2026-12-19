import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var appliedDockIcon: (style: DockIconStyle, dark: Bool)?
    private var launcherWindow: LauncherWindow!
    private var viewController: LauncherViewController!
    private var settingsController: SettingsWindowController?
    private var statusItem: NSStatusItem?
    private var isLauncherVisible = false
    private var inactiveCloseTimer: Timer?
    private var idlePurgeTimer: Timer?
    private var menuLanguage: AppLanguage?
    private var appliedPreferences: LauncherPreferences?
    private var launcherAppearanceNeedsRefresh = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        launcherWindow = LauncherWindow()
        viewController = LauncherViewController()
        viewController.view.frame = launcherWindow.containerView.bounds
        viewController.view.autoresizingMask = [.width, .height]
        launcherWindow.containerView.addSubview(viewController.view)
        launcherWindow.onScrollWheel = { [weak self] in self?.viewController.handleScrollWheel($0) ?? false }
        viewController.onRequestDismiss = { [weak self] in self?.hideLauncher() }
        viewController.onRequestOpenSettings = { [weak self] in self?.openSettings() }
        LayoutStore.shared.onPreferencesChanged = { [weak self] in self?.applyPreferences() }
        HotKeyManager.shared.onTrigger = { [weak self] in self?.toggleLauncher() }
        HotKeyManager.shared.onGlobalPinch = { [weak self] in self?.showLauncher() }
        applyPreferences()
        showLauncher()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.prewarmSettingsIfNeeded() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotKeyManager.shared.configureGlobalPinch(enabled: false)
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(menuItem(L("Open Launcher", "打开 Launcher"), #selector(showLauncher), self))
        menu.addItem(menuItem(L("Settings…", "设置…"), #selector(openSettings), self))
        return menu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        toggleLauncher()
        return false
    }

    func applicationWillResignActive(_ notification: Notification) {
        guard isLauncherVisible, settingsController?.window?.isVisible != true,
              let delay = LayoutStore.shared.preferences.closeWhenInactive.delaySeconds else { return }
        if delay <= 0 {
            hideLauncher()
        } else {
            inactiveCloseTimer?.invalidate()
            inactiveCloseTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                if self?.isLauncherVisible == true && !NSApp.isActive { self?.hideLauncher() }
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        inactiveCloseTimer?.invalidate()
        inactiveCloseTimer = nil
    }

    @objc func toggleLauncher() { isLauncherVisible ? hideLauncher() : showLauncher() }

    @objc func showLauncher() {
        guard !isLauncherVisible else { return }
        isLauncherVisible = true
        inactiveCloseTimer?.invalidate()
        idlePurgeTimer?.invalidate()
        idlePurgeTimer = nil
        launcherWindow.prepareOnPreferredScreen()
        if launcherAppearanceNeedsRefresh {
            viewController.refreshVisibleAppearances()
            launcherAppearanceNeedsRefresh = false
        }
        viewController.prepareForShow()
        launcherWindow.presentAnimated()
    }

    func hideLauncher(immediately: Bool = false) {
        guard isLauncherVisible else { return }
        isLauncherVisible = false
        inactiveCloseTimer?.invalidate()
        if immediately { launcherWindow.dismissImmediately() } else { launcherWindow.dismissAnimated() }
        viewController.prepareForHide()
        idlePurgeTimer?.invalidate()
        idlePurgeTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            guard let self, !self.isLauncherVisible, self.settingsController?.window?.isVisible != true else { return }
            IconRenderer.shared.purgeTransientCaches()
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win === settingsController?.window, !isLauncherVisible {
            IconRenderer.shared.purgeTransientCaches()
        }
    }

    private func prewarmSettingsIfNeeded() {
        guard settingsController == nil else { return }
        let sc = SettingsWindowController()
        sc.window?.delegate = self
        sc.syncFromStore()
        settingsController = sc
    }

    private func applyPreferences() {
        let prefs = LayoutStore.shared.preferences, prev = appliedPreferences
        appliedPreferences = prefs
        if menuLanguage != AppLanguage.current {
            menuLanguage = AppLanguage.current
            setupMainMenu()
            statusItem?.menu = makeStatusMenu()
        }
        let policy: NSApplication.ActivationPolicy = prefs.keepInDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        if appliedDockIcon?.style != prefs.dockIconStyle || appliedDockIcon?.dark != prefs.alwaysUseDarkDockVariant {
            NSApp.applicationIconImage = IconRenderer.shared.renderDockIcon(style: prefs.dockIconStyle, darkVariant: prefs.alwaysUseDarkDockVariant, size: 256)
            appliedDockIcon = (prefs.dockIconStyle, prefs.alwaysUseDarkDockVariant)
        }
        if !prefs.hideMenuBarIcon { installStatusItemIfNeeded() } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item); statusItem = nil
        }
        if prev?.launchAtLogin != prefs.launchAtLogin {
            let service = SMAppService.mainApp
            if prefs.launchAtLogin && service.status != .enabled { try? service.register() }
            else if !prefs.launchAtLogin && service.status == .enabled { try? service.unregister() }
        }
        if prev?.hotCorner != prefs.hotCorner { HotKeyManager.shared.configure(hotCorner: prefs.hotCorner) }
        if prev?.pinchGestureEnabled != prefs.pinchGestureEnabled { HotKeyManager.shared.configureGlobalPinch(enabled: prefs.pinchGestureEnabled) }
        if prev?.showDock != prefs.showDock || prev?.dimBackground != prefs.dimBackground || prev?.language != prefs.language {
            launcherWindow.applyAppearancePreferences()
        }
        if isLauncherVisible, prev?.customWallpaperFilename != prefs.customWallpaperFilename { launcherWindow.refreshBackground() }
        if prev?.showDock != prefs.showDock || prev?.language != prefs.language || prev?.showLiveIcons != prefs.showLiveIcons
            || prev?.showAppNames != prefs.showAppNames
            || prev?.showRunningIndicator != prefs.showRunningIndicator || prev?.showNotificationBadges != prefs.showNotificationBadges
            || prev?.gridColumns != prefs.gridColumns || prev?.gridRows != prefs.gridRows {
            if isLauncherVisible { viewController.refreshVisibleAppearances() } else { launcherAppearanceNeedsRefresh = true }
        } else if prev?.iconStyle != prefs.iconStyle {
            viewController.refreshIconStyle()
        }
    }

    private func installStatusItemIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let img = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "Launcher")
        img?.isTemplate = true
        item.button?.image = img
        item.menu = makeStatusMenu()
        statusItem = item
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(menuItem(L("Open Launcher", "打开 Launcher"), #selector(toggleLauncher), self))
        menu.addItem(.separator())
        let styleMenu = NSMenu()
        for style in IconStyle.allCases {
            let mi = menuItem(style == .standard ? L(style.displayName, "默认") : L(style.displayName, "透明"), #selector(selectStyleFromMenu(_:)), self)
            mi.representedObject = style.rawValue
            styleMenu.addItem(mi)
        }
        let styleItem = NSMenuItem(title: L("Icon Style", "图标样式"), action: nil, keyEquivalent: "")
        styleItem.submenu = styleMenu
        menu.addItem(styleItem)
        menu.addItem(menuItem(L("Edit Pages", "编辑页面"), #selector(openEditPagesFromMenu), self))
        menu.addItem(menuItem(L("Refresh Apps", "刷新应用"), #selector(refreshAppsFromMenu), self))
        menu.addItem(.separator())
        menu.addItem(menuItem(L("Settings…", "设置…"), #selector(openSettings), self, ","))
        menu.addItem(.separator())
        menu.addItem(menuItem(L("Quit Launcher", "退出 Launcher"), #selector(NSApplication.terminate(_:)), NSApp, "q"))
        return menu
    }

    @objc private func selectStyleFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let style = IconStyle(rawValue: raw) else { return }
        LayoutStore.shared.updatePreferences { $0.iconStyle = style }
        if settingsController?.window?.isVisible == true { settingsController?.syncFromStore() }
    }

    @objc private func openEditPagesFromMenu() { showLauncher(); viewController.toggleEditPages() }

    @objc private func refreshAppsFromMenu() {
        IconRenderer.shared.clearCache()
        LayoutStore.shared.refreshInstalledApps()
    }

    @objc func openSettings() {
        hideLauncher(immediately: true)
        if settingsController == nil {
            let sc = SettingsWindowController()
            sc.window?.delegate = self
            settingsController = sc
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsController?.showWindow(nil)
        settingsController?.window?.makeKeyAndOrderFront(nil)
        settingsController?.syncFromStore(deferPreview: true)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem(), appMenu = NSMenu(title: "Launcher")
        appMenu.addItem(menuItem(L("About Launcher", "关于 Launcher"), #selector(NSApplication.orderFrontStandardAboutPanel(_:)), NSApp))
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem(L("Settings…", "设置…"), #selector(openSettings), self, ","))
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem(L("Quit Launcher", "退出 Launcher"), #selector(NSApplication.terminate(_:)), NSApp, "q"))
        appItem.submenu = appMenu; mainMenu.addItem(appItem)

        let editItem = NSMenuItem(), editMenu = NSMenu(title: L("Edit", "编辑"))
        for (en, zh, sel, key) in [("Cut", "剪切", #selector(NSText.cut(_:)), "x"), ("Copy", "拷贝", #selector(NSText.copy(_:)), "c"),
                                   ("Paste", "粘贴", #selector(NSText.paste(_:)), "v"), ("Select All", "全选", #selector(NSText.selectAll(_:)), "a")] {
            editMenu.addItem(NSMenuItem(title: L(en, zh), action: sel, keyEquivalent: key))
        }
        editItem.submenu = editMenu; mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }

    private func menuItem(_ title: String, _ action: Selector, _ target: AnyObject, _ key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key); item.target = target; return item
    }
}
