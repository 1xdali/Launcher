import AppKit
import Foundation
import ImageIO

final class LayoutStore {
    static let shared = LayoutStore()
    static let maxUndoSteps = 50
    static let defaultPageCapacity = 35
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    var pageCapacity: Int { preferences.pageCapacity }
    var customWallpaperURL: URL? {
        guard let name = preferences.customWallpaperFilename, UUID(uuidString: name) != nil else { return nil }
        return supportDirectory.appendingPathComponent(name)
    }

    private typealias GridSize = (columns: Int, rows: Int)
    private struct UndoEntry {
        let state: LayoutState
        let actionName: String
        let grid: GridSize?
    }
    private struct AppDiscovery: Codable, Equatable { var installedPaths: Set<String>; var unopenedPaths: Set<String> }

    private(set) var layout = LayoutState(pages: [PageModel()])
    private(set) var preferences = LauncherPreferences()
    private(set) var allInstalledApps: [AppItem] = []

    private var undoStack: [UndoEntry] = []
    private var redoStack: [UndoEntry] = []
    var onLayoutChanged: (() -> Void)?
    var onPreferencesChanged: (() -> Void)?
    var onNewAppMarksChanged: (() -> Void)?

    private let supportDirectory: URL
    private let layoutFileURL: URL
    private let prefsFileURL: URL
    private let appDiscoveryFileURL: URL
    private var appDiscovery: AppDiscovery?
    private var openedBeforeDiscovery = Set<String>()
    private var workspaceLaunchObserver: NSObjectProtocol?
    private let scanQueue = DispatchQueue(label: "Launcher.appScan", qos: .utility)
    private var scanGeneration = 0
    private var scanInProgress = false

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        supportDirectory = appSupport.appendingPathComponent("Launcher", isDirectory: true)
        layoutFileURL = supportDirectory.appendingPathComponent("layout.json")
        prefsFileURL = supportDirectory.appendingPathComponent("preferences.json")
        appDiscoveryFileURL = supportDirectory.appendingPathComponent("app-discovery.json")

        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: prefsFileURL),
           let decoded = try? Self.decoder.decode(LauncherPreferences.self, from: data) { preferences = decoded }
        AppLanguage.current = preferences.language
        if let data = try? Data(contentsOf: appDiscoveryFileURL) {
            appDiscovery = try? Self.decoder.decode(AppDiscovery.self, from: data)
        }
        loadOrBuildLayout()
        workspaceLaunchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let url = app.bundleURL else { return }
            self?.noteAppOpened(at: url)
        }
    }

    deinit {
        if let workspaceLaunchObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceLaunchObserver) }
    }

    // MARK: - Persistence & Preferences

    func updatePreferences(_ mutate: (inout LauncherPreferences) -> Void) {
        var updated = preferences
        mutate(&updated)
        updated.gridColumns = updated.clampedGridColumns
        updated.gridRows = updated.clampedGridRows
        guard updated != preferences else { return }
        try? savePreferences(updated)
        applyPreferences(updated)
    }

    private func savePreferences(_ updated: LauncherPreferences) throws {
        try Self.encoder.encode(updated).write(to: prefsFileURL, options: .atomic)
    }

    private func applyPreferences(_ updated: LauncherPreferences) {
        let oldCap = preferences.pageCapacity
        preferences = updated
        AppLanguage.current = preferences.language
        if preferences.pageCapacity != oldCap { reflowPagesForGridCapacity() }
        onPreferencesChanged?()
    }

    func importWallpaper(from sourceURL: URL, completion: @escaping (Result<Void, Error>) -> Void) {
        let dest = supportDirectory.appendingPathComponent(UUID().uuidString)
        DispatchQueue.global(qos: .userInitiated).async {
            let copied = Result {
                let accessed = sourceURL.startAccessingSecurityScopedResource()
                defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }
                try FileManager.default.copyItem(at: sourceURL.resolvingSymlinksInPath(), to: dest)
                guard let src = CGImageSourceCreateWithURL(dest as CFURL, nil),
                      CGImageSourceCreateThumbnailAtIndex(src, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceThumbnailMaxPixelSize: 256
                      ] as CFDictionary) != nil else { throw CocoaError(.fileReadCorruptFile) }
            }
            DispatchQueue.main.async {
                let result = Result { try copied.get(); try self.setCustomWallpaper(dest) }
                if case .failure = result { try? FileManager.default.removeItem(at: dest) }
                completion(result)
            }
        }
    }

    func useDesktopWallpaper() throws { try setCustomWallpaper(nil) }

    private func setCustomWallpaper(_ url: URL?) throws {
        let prev = customWallpaperURL
        var updated = preferences
        updated.customWallpaperFilename = url?.lastPathComponent
        guard updated != preferences else { return }
        try savePreferences(updated)
        applyPreferences(updated)
        if let prev { try? FileManager.default.removeItem(at: prev) }
    }

    private func reflowPagesForGridCapacity() {
        let updated = LayoutState(pages: paginate(layout.pages.flatMap(\.items)), schemaVersion: LayoutState.currentSchemaVersion)
        if layout != updated { layout = updated; commitLayout() }
    }

    private func paginate(_ items: [GridItem]) -> [PageModel] {
        let cap = pageCapacity
        var pages: [PageModel] = []
        var i = 0
        while i < items.count {
            let end = min(i + cap, items.count)
            pages.append(PageModel(items: Array(items[i..<end])))
            i = end
        }
        return pages.isEmpty ? [PageModel()] : pages
    }

    private func saveLayout() {
        if let data = try? Self.encoder.encode(layout) { try? data.write(to: layoutFileURL, options: .atomic) }
    }

    private func commitLayout() {
        saveLayout()
        onLayoutChanged?()
    }

    private func loadOrBuildLayout() {
        let installed = Self.scanInstalledApps()
        if let installed { updateAppCatalog(installed) }
        if let data = try? Data(contentsOf: layoutFileURL),
           let decoded = try? Self.decoder.decode(LayoutState.self, from: data),
           !decoded.pages.isEmpty, decoded.schemaVersion >= LayoutState.currentSchemaVersion {
            layout = decoded
            if installed != nil {
                layout = reconciledLayout(decoded)
                if layout != decoded { saveLayout() }
            } else {
                allInstalledApps = allAppsInLayout()
            }
        } else if installed != nil {
            layout = buildDefaultLayout(from: allInstalledApps)
            saveLayout()
        }
    }

    // MARK: - App Discovery

    func refreshInstalledApps() {
        cancelPendingScan()
        if let apps = Self.scanInstalledApps() { applyAppScan(apps) }
    }

    func discoverInstalledApps(canApply: @escaping () -> Bool) {
        guard !scanInProgress else { return }
        scanInProgress = true
        scanGeneration += 1
        let gen = scanGeneration
        scanQueue.async { [weak self] in
            let apps = Self.scanInstalledApps()
            DispatchQueue.main.async { [weak self] in self?.finishAppScan(apps, generation: gen, canApply: canApply) }
        }
    }

    private func finishAppScan(_ apps: [AppItem]?, generation: Int, canApply: @escaping () -> Bool) {
        guard generation == scanGeneration else { return }
        if let apps, Set(apps) != Set(allInstalledApps), !canApply() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self, generation == self.scanGeneration else { return }
                if canApply() { self.scanInProgress = false; self.discoverInstalledApps(canApply: canApply) }
                else { self.finishAppScan(apps, generation: generation, canApply: canApply) }
            }
            return
        }
        scanInProgress = false
        if let apps { applyAppScan(apps) }
    }

    private func cancelPendingScan() { scanGeneration += 1; scanInProgress = false }

    private func applyAppScan(_ apps: [AppItem]) {
        let changed = Set(apps) != Set(allInstalledApps)
        let marksChanged = updateAppCatalog(apps)
        if changed {
            let reconciled = reconciledLayout(layout)
            reconcileUndoHistory()
            if layout != reconciled { layout = reconciled; commitLayout() }
        }
        if marksChanged { onNewAppMarksChanged?() }
    }

    private func reconcileUndoHistory() {
        func reconcile(_ entry: UndoEntry) -> UndoEntry {
            let capacity = entry.grid.map { $0.columns * $0.rows }
            return UndoEntry(state: reconciledLayout(entry.state, capacity: capacity),
                             actionName: entry.actionName, grid: entry.grid)
        }
        undoStack = undoStack.map(reconcile)
        redoStack = redoStack.map(reconcile)
    }

    @discardableResult
    private func updateAppCatalog(_ apps: [AppItem]) -> Bool {
        allInstalledApps = apps
        let installedPaths = Set(apps.map(\.path))
        let runningPaths = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path })
        var unopened = Set<String>()
        if let appDiscovery {
            unopened = appDiscovery.unopenedPaths.intersection(installedPaths)
                .union(installedPaths.subtracting(appDiscovery.installedPaths))
                .subtracting(openedBeforeDiscovery)
                .subtracting(runningPaths)
        }
        openedBeforeDiscovery.formIntersection(runningPaths)
        openedBeforeDiscovery.subtract(installedPaths)
        let updated = AppDiscovery(installedPaths: installedPaths, unopenedPaths: unopened)
        let marksChanged = unopened != (appDiscovery?.unopenedPaths ?? [])
        if updated != appDiscovery {
            appDiscovery = updated
            if let data = try? Self.encoder.encode(updated) { try? data.write(to: appDiscoveryFileURL, options: .atomic) }
        }
        return marksChanged
    }

    func isNewApp(_ app: AppItem) -> Bool { appDiscovery?.unopenedPaths.contains(app.path) == true }

    func noteAppOpened(at url: URL) {
        let path = url.path
        guard appDiscovery?.installedPaths.contains(path) == true else { openedBeforeDiscovery.insert(path); return }
        guard appDiscovery?.unopenedPaths.remove(path) != nil else { return }
        if let appDiscovery, let data = try? Self.encoder.encode(appDiscovery) {
            try? data.write(to: appDiscoveryFileURL, options: .atomic)
        }
        onNewAppMarksChanged?()
    }

    private func reconciledLayout(_ previous: LayoutState, capacity: Int? = nil) -> LayoutState {
        var next = previous
        let capacity = capacity ?? pageCapacity
        let byPath = Dictionary(uniqueKeysWithValues: allInstalledApps.map { ($0.path, $0) })
        var seen = Set<String>()

        for p in next.pages.indices {
            var items: [GridItem] = []
            for item in next.pages[p].items {
                switch item {
                case .app(let app):
                    if let fresh = byPath[app.path] { items.append(.app(fresh)); seen.insert(fresh.path) }
                case .folder(var folder):
                    let prevCount = folder.apps.count
                    folder.apps = folder.apps.compactMap { app in
                        guard let fresh = byPath[app.path] else { return nil }
                        seen.insert(fresh.path); return fresh
                    }
                    if folder.apps.count == prevCount || folder.apps.count >= 2 ||
                        ((folder.name == "其他" || folder.name == "游戏") && !folder.apps.isEmpty) {
                        items.append(.folder(folder))
                    } else if let single = folder.apps.first { items.append(.app(single)) }
                }
            }
            next.pages[p].items = items
        }

        for app in allInstalledApps where !seen.contains(app.path) {
            if next.pages.isEmpty || next.pages[next.pages.count - 1].items.count >= capacity {
                next.pages.append(PageModel(items: [.app(app)]))
            } else {
                next.pages[next.pages.count - 1].items.append(.app(app))
            }
        }
        return next
    }

    private func buildDefaultLayout(from apps: [AppItem]) -> LayoutState {
        typealias Matcher = ([String], [String])
        func matches(_ m: Matcher, _ app: AppItem) -> Bool {
            if let bid = app.bundleIdentifier?.lowercased(), m.0.contains(where: { $0.lowercased() == bid }) { return true }
            let raw = app.name.lowercased(), loc = app.localizedName.lowercased()
            return m.1.contains(where: { let n = $0.lowercased(); return n == raw || n == loc })
        }
        func extract(_ matchers: [Matcher], from list: inout [AppItem]) -> [AppItem] {
            matchers.compactMap { m in list.firstIndex(where: { matches(m, $0) }).map { list.remove(at: $0) } }
        }

        let page1Matchers: [Matcher] = [
            (["com.apple.AppStore"], ["App Store"]), (["com.apple.Safari"], ["Safari"]),
            (["com.apple.mail"], ["Mail", "邮件"]), (["com.apple.AddressBook"], ["Contacts", "通讯录"]),
            (["com.apple.iCal"], ["Calendar", "日历"]), (["com.apple.reminders"], ["Reminders", "提醒事项"]),
            (["com.apple.Notes"], ["Notes", "备忘录"]), (["com.apple.FaceTime"], ["FaceTime", "FaceTime 通话"]),
            (["com.apple.MobileSMS"], ["Messages", "信息"]), (["com.apple.Maps"], ["Maps", "地图"]),
            (["com.apple.findmy"], ["Find My", "查找"]), (["com.apple.PhotoBooth"], ["Photo Booth", "大头贴"]),
            (["com.apple.GenerativePlaygroundApp", "com.apple.ImagePlayground"], ["Image Playground", "图乐园"]),
            (["com.apple.Photos"], ["Photos", "照片"]), (["com.apple.Music"], ["Music", "音乐"]),
            (["com.apple.podcasts"], ["Podcasts", "播客"]), (["com.apple.TV"], ["TV", "Videos", "Apple TV", "视频"]),
            (["com.apple.VoiceMemos"], ["Voice Memos", "语音备忘录"]), (["com.apple.weather"], ["Weather", "天气"]),
            (["com.apple.news"], ["News", "新闻"]), (["com.apple.stocks"], ["Stocks", "股市"]),
            (["com.apple.iBooksX", "com.apple.Books"], ["Books", "图书"]), (["com.apple.clock"], ["Clock", "时钟"]),
            (["com.apple.calculator"], ["Calculator", "计算器"]), (["com.apple.freeform"], ["Freeform", "无边记"]),
            (["com.apple.Home"], ["Home", "家庭"]), (["com.apple.Siri"], ["Siri"]),
            (["com.apple.ScreenContinuity", "com.apple.iPhoneMirroring"], ["iPhone Mirroring", "iPhone 镜像"]),
            (["com.apple.Passwords"], ["Passwords", "密码"]),
            (["com.apple.systempreferences"], ["System Settings", "System Preferences", "系统设置"])
        ]
        let gameMatchers: [Matcher] = [
            (["com.apple.Chess"], ["Chess", "国际象棋"]),
            (["com.apple.games", "com.apple.Games", "com.apple.GameOverlay", "com.apple.GameCenter"], ["Games", "游戏"])
        ]
        let otherMatchers: [Matcher] = [
            (["com.apple.shortcuts"], ["Shortcuts", "快捷指令"]), (["com.apple.QuickTimePlayerX"], ["QuickTime Player"]),
            (["com.apple.Dictionary"], ["Dictionary", "词典"]), (["com.apple.Stickies"], ["Stickies", "便笺"]),
            (["com.apple.FontBook"], ["Font Book", "字体册"]),
            (["com.apple.MigrateAssistant", "com.apple.ScreenSharing"], ["Migration Assistant", "Screen Sharing", "迁移助理", "屏幕共享"]),
            (["com.apple.exposelauncher"], ["Mission Control", "调度中心"]),
            (["com.apple.backup.launcher"], ["Time Machine", "时间机器"]), (["com.apple.Preview"], ["Preview", "预览"])
        ]

        var remaining = apps
        let pinned = extract(page1Matchers, from: &remaining)
        let games = extract(gameMatchers, from: &remaining)
        var other = remaining.filter { $0.path.hasPrefix("/System/Applications/") || $0.path.hasPrefix("/System/Library/CoreServices/Applications/") }
        var thirdParty = remaining.filter { !$0.path.hasPrefix("/System/Applications/") && !$0.path.hasPrefix("/System/Library/CoreServices/Applications/") }
        var orderedOther = extract(otherMatchers, from: &other)
        other.sort { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        orderedOther.append(contentsOf: other)
        thirdParty.sort { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }

        var items: [GridItem] = pinned.map(GridItem.app)
        if !orderedOther.isEmpty { items.append(.folder(FolderItem(name: "其他", apps: orderedOther))) }
        if !games.isEmpty { items.append(.folder(FolderItem(name: "游戏", apps: games))) }
        items.append(contentsOf: thirdParty.map(GridItem.app))
        return LayoutState(pages: paginate(items), schemaVersion: LayoutState.currentSchemaVersion)
    }

    private static func scanInstalledApps() -> [AppItem]? {
        let fm = FileManager.default
        let dirs = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]
        var found: [AppItem] = []
        var seen = Set<String>()
        let ownId = Bundle.main.bundleIdentifier

        for dir in dirs {
            let contents: [URL]
            do {
                contents = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.localizedNameKey], options: [.skipsHiddenFiles])
            } catch let error as NSError {
                if error.domain == NSCocoaErrorDomain, [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) { continue }
                return nil
            }
            for url in contents where url.pathExtension.lowercased() == "app" {
                let path = url.resolvingSymlinksInPath().path
                var isDir: ObjCBool = false
                guard !seen.contains(path), fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
                let bid = Bundle(url: url)?.bundleIdentifier
                if (ownId != nil && bid == ownId) || url.lastPathComponent == "Launcher.app" { continue }
                let raw = url.deletingPathExtension().lastPathComponent
                let loc = (try? url.resourceValues(forKeys: [.localizedNameKey]).localizedName)
                    .map { $0.hasSuffix(".app") ? String($0.dropLast(4)) : $0 } ?? raw
                seen.insert(path)
                found.append(AppItem(id: path, name: raw, localizedName: loc, bundleIdentifier: bid, path: path))
            }
        }
        return found
    }

    func allAppsInLayout() -> [AppItem] {
        layout.pages.flatMap { page in
            page.items.flatMap { item -> [AppItem] in
                switch item {
                case .app(let app): return [app]
                case .folder(let folder): return folder.apps
                }
            }
        }
    }

    // MARK: - Undo / Redo

    private var gridSize: GridSize { (preferences.gridColumns, preferences.gridRows) }

    private func recordUndo(_ name: String, grid: GridSize? = nil) {
        undoStack.append(UndoEntry(state: layout, actionName: name, grid: grid))
        if undoStack.count > Self.maxUndoSteps { undoStack.removeFirst(undoStack.count - Self.maxUndoSteps) }
        redoStack.removeAll()
    }

    @discardableResult func undo() -> String? {
        guard let entry = undoStack.popLast() else { return nil }
        redoStack.append(historySnapshot(for: entry))
        return restoreHistory(entry)
    }

    @discardableResult func redo() -> String? {
        guard let entry = redoStack.popLast() else { return nil }
        undoStack.append(historySnapshot(for: entry))
        return restoreHistory(entry)
    }

    private func historySnapshot(for entry: UndoEntry) -> UndoEntry {
        UndoEntry(state: layout, actionName: entry.actionName, grid: entry.grid == nil ? nil : gridSize)
    }

    private func restoreHistory(_ entry: UndoEntry) -> String {
        let gridChanged = entry.grid.map(setGridForLayout) ?? false
        layout = entry.state
        cascadeOverflowIfNeeded(startingAt: 0)
        commitLayout()
        if gridChanged { onPreferencesChanged?() }
        return entry.actionName
    }

    // Reset and history already supply a layout for the new grid size.
    private func setGridForLayout(_ size: GridSize) -> Bool {
        guard gridSize != size else { return false }
        preferences.gridColumns = size.columns
        preferences.gridRows = size.rows
        try? savePreferences(preferences)
        return true
    }

    // MARK: - Layout Mutations

    enum AppDragSource { case grid(page: Int, index: Int), folder(id: String, index: Int) }
    enum AppDropDestination { case grid(page: Int, index: Int), newFolder(page: Int, index: Int), folder(id: String, index: Int?) }

    @discardableResult
    func moveItem(fromPage: Int, fromIndex: Int, toPage: Int, toIndex: Int) -> Bool {
        guard layout.pages.indices.contains(fromPage), layout.pages[fromPage].items.indices.contains(fromIndex),
              (0...layout.pages.count).contains(toPage), toIndex >= 0 else { return false }
        let same = fromPage == toPage
        let targetCount = toPage < layout.pages.count ? layout.pages[toPage].items.count : 0
        let ins = min(toIndex, targetCount - (same ? 1 : 0))
        guard !same || fromIndex != ins else { return false }
        recordUndo("Move Item")
        if toPage == layout.pages.count { layout.pages.append(PageModel()) }
        let item = layout.pages[fromPage].items.remove(at: fromIndex)
        layout.pages[toPage].items.insert(item, at: ins)
        cascadeOverflowIfNeeded(startingAt: toPage)
        commitLayout()
        return true
    }

    @discardableResult
    func dropApp(_ app: AppItem, from source: AppDragSource, at destination: AppDropDestination) -> Bool {
        let srcPage: Int, srcIndex: Int, dragged: AppItem
        var srcFolder: FolderItem?, folderAppIdx: Int?
        switch source {
        case .grid(let p, let i):
            guard case .app(let stored)? = gridItem(page: p, index: i), stored.id == app.id else { return false }
            (srcPage, srcIndex, dragged) = (p, i, stored)
        case .folder(let id, let i):
            guard let loc = folderLocation(id: id), loc.folder.apps.indices.contains(i), loc.folder.apps[i].id == app.id else { return false }
            (srcPage, srcIndex, srcFolder, folderAppIdx, dragged) = (loc.page, loc.index, loc.folder, i, loc.folder.apps[i])
        }

        switch destination {
        case .grid(let p, let i):
            guard (0...layout.pages.count).contains(p), i >= 0 else { return false }
            guard let srcFolder, let folderAppIdx else { return moveItem(fromPage: srcPage, fromIndex: srcIndex, toPage: p, toIndex: i) }
            recordUndo("Remove from Folder")
            removeDraggedApp(page: srcPage, index: srcIndex, folder: srcFolder, appIndex: folderAppIdx)
            if p == layout.pages.count { layout.pages.append(PageModel()) }
            let adj = p == srcPage && srcFolder.apps.count == 1 && i > srcIndex ? i - 1 : i
            layout.pages[p].items.insert(.app(dragged), at: max(0, min(adj, layout.pages[p].items.count)))
            cascadeOverflowIfNeeded(startingAt: p)
        case .newFolder(let p, let i):
            guard srcPage != p || srcIndex != i, case .app(let target)? = gridItem(page: p, index: i), target.id != app.id else { return false }
            recordUndo("Create Folder")
            layout.pages[p].items[i] = .folder(FolderItem(name: suggestedFolderName(for: [target, dragged]), apps: [target, dragged]))
            removeDraggedApp(page: srcPage, index: srcIndex, folder: srcFolder, appIndex: folderAppIdx)
        case .folder(let id, let i):
            if srcFolder?.id == id {
                guard let folderAppIdx, let i else { return false }
                return moveAppWithinFolder(folderId: id, fromIndex: folderAppIdx, toIndex: i)
            }
            guard var loc = folderLocation(id: id), i.map({ $0 >= 0 }) != false,
                  !loc.folder.apps.contains(where: { $0.id == app.id }) else { return false }
            recordUndo("Add to Folder")
            loc.folder.apps.insert(dragged, at: max(0, min(i ?? loc.folder.apps.count, loc.folder.apps.count)))
            layout.pages[loc.page].items[loc.index] = .folder(loc.folder)
            removeDraggedApp(page: srcPage, index: srcIndex, folder: srcFolder, appIndex: folderAppIdx)
        }
        commitLayout()
        return true
    }

    private func gridItem(page: Int, index: Int) -> GridItem? {
        guard layout.pages.indices.contains(page), layout.pages[page].items.indices.contains(index) else { return nil }
        return layout.pages[page].items[index]
    }

    private func folderLocation(id: String) -> (page: Int, index: Int, folder: FolderItem)? {
        for (p, model) in layout.pages.enumerated() {
            for (i, item) in model.items.enumerated() {
                if case .folder(let f) = item, f.id == id { return (p, i, f) }
            }
        }
        return nil
    }

    private func removeDraggedApp(page: Int, index: Int, folder: FolderItem?, appIndex: Int?) {
        if var folder, let appIndex {
            folder.apps.remove(at: appIndex)
            if !folder.apps.isEmpty { layout.pages[page].items[index] = .folder(folder); return }
        }
        layout.pages[page].items.remove(at: index)
    }

    func renameFolder(folderId: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var loc = folderLocation(id: folderId), loc.folder.name != trimmed else { return }
        recordUndo("Rename Folder")
        loc.folder.name = trimmed
        layout.pages[loc.page].items[loc.index] = .folder(loc.folder)
        commitLayout()
    }

    @discardableResult
    func moveAppWithinFolder(folderId: String, fromIndex: Int, toIndex: Int) -> Bool {
        guard var loc = folderLocation(id: folderId), loc.folder.apps.indices.contains(fromIndex), toIndex >= 0 else { return false }
        let ins = min(toIndex, loc.folder.apps.count - 1)
        guard ins != fromIndex else { return false }
        recordUndo("Reorder Folder")
        let app = loc.folder.apps.remove(at: fromIndex)
        loc.folder.apps.insert(app, at: ins)
        layout.pages[loc.page].items[loc.index] = .folder(loc.folder)
        commitLayout()
        return true
    }

    func folder(withId id: String) -> FolderItem? { folderLocation(id: id)?.folder }

    func reorderPages(fromIndex: Int, toIndex: Int) {
        guard layout.pages.indices.contains(fromIndex), layout.pages.indices.contains(toIndex), fromIndex != toIndex else { return }
        recordUndo("Reorder Pages")
        layout.pages.insert(layout.pages.remove(at: fromIndex), at: toIndex)
        commitLayout()
    }

    func addEmptyPage() {
        recordUndo("Add Page")
        layout.pages.append(PageModel())
        commitLayout()
    }

    func deleteEmptyPage(at index: Int) {
        guard layout.pages.count > 1, layout.pages.indices.contains(index), layout.pages[index].items.isEmpty else { return }
        recordUndo("Delete Page")
        layout.pages.remove(at: index)
        commitLayout()
    }

    func resetLayout() {
        let defaults: GridSize = (LauncherPreferences.defaultGridColumns, LauncherPreferences.defaultGridRows)
        recordUndo("Reset Layout", grid: gridSize == defaults ? nil : gridSize)
        cancelPendingScan()
        var marksChanged = false
        if let apps = Self.scanInstalledApps() {
            let changed = Set(apps) != Set(allInstalledApps)
            marksChanged = updateAppCatalog(apps)
            if changed { reconcileUndoHistory() }
        }
        let gridChanged = setGridForLayout(defaults)
        layout = buildDefaultLayout(from: allInstalledApps)
        commitLayout()
        if gridChanged { onPreferencesChanged?() }
        if marksChanged { onNewAppMarksChanged?() }
    }

    private func cascadeOverflowIfNeeded(startingAt pageIndex: Int) {
        let cap = pageCapacity
        var idx = pageIndex
        while idx < layout.pages.count {
            while layout.pages[idx].items.count > cap {
                let overflow = layout.pages[idx].items.removeLast()
                if idx + 1 >= layout.pages.count { layout.pages.append(PageModel(items: [overflow])) }
                else { layout.pages[idx + 1].items.insert(overflow, at: 0) }
            }
            idx += 1
        }
    }

    private func suggestedFolderName(for apps: [AppItem]) -> String {
        let names = apps.map { $0.displayTitle.lowercased() }.joined(separator: " ")
        if ["xcode", "terminal", "code", "git"].contains(where: names.contains) { return "Developer" }
        if ["music", "spotify", "tv", "podcast"].contains(where: names.contains) { return "Media" }
        if ["notes", "pages", "numbers", "calendar", "reminder"].contains(where: names.contains) { return "Productivity" }
        if ["mail", "message", "slack", "discord"].contains(where: names.contains) { return "Social" }
        return "Folder"
    }
}
