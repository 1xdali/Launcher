import AppKit
import QuartzCore

final class LauncherViewController: NSViewController, SearchBarViewDelegate, PageControlViewDelegate,
                                    FolderOverlayViewDelegate, EditPagesOverlayViewDelegate {
    var onRequestDismiss: (() -> Void)?
    var onRequestOpenSettings: (() -> Void)?

    private let iconStyleControl = LauncherIconStyleControl()
    private let searchBar = SearchBarView()
    private let settingsButton = LauncherSettingsButton()
    private let viewportView = NSView()
    private let pagesTrackView = NSView()
    private var pageViews: [GridPageView] = []
    private let searchGridView = GridPageView(pageIndex: 0, items: [], showsResultNames: true)
    private var searchIndex = FuzzySearch(apps: [])
    private weak var pressedSearchTile: AppTileView?
    private weak var keyboardSelectedTile: AppTileView?
    private let pageControl = PageControlView()
    private let emptySearchLabel = NSTextField(labelWithString: "")
    private let toastView = ToastHUDView()

    private var activeFolderOverlay: FolderOverlayView?
    private var closingFolderOverlay: FolderOverlayView?
    private var hiddenFolderId: String?
    private var editPagesOverlay: EditPagesOverlayView?

    private(set) var currentPage = 0
    private var isSearching = false
    private var searchResults: [AppItem] = []
    private var selectedIndex: Int?
    private lazy var pageMotion = PageMotion(track: pagesTrackView)

    private var dragStartPoint: NSPoint?
    private var draggingSourcePage: Int?
    private var draggingSourceIndex: Int?
    private var draggingItem: GridItem?
    private var draggingSourceFolder: String?
    private var floatingIconView: DraggedIconView?
    private var isDragging = false
    private var dragLocationInWindow: NSPoint?
    private weak var folderDropPreviewTile: AppTileView?
    private var dragEventMonitor: Any?
    private var gridPreviewTimer: Timer?
    private var pendingGridPreview: (page: Int, index: Int)?
    private var hasTemporaryDragPage = false
    private var edgeFlipTimer: Timer?
    private var edgeFlipDirection = 0
    private var liveClockTimer: Timer?
    private let iconStyleQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Launcher.iconStyle"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private var iconStyleRender: BlockOperation?
    private var iconStylePrewarm: BlockOperation?

    override func loadView() {
        let root = InteractiveRootView()
        root.onKeyDown = { [weak self] in self?.handleKeyDown($0) ?? false }
        root.onMouseDown = { [weak self] in self?.handleMouseDown($0) }
        root.onMouseDragged = { [weak self] in self?.handleMouseDragged($0) }
        root.onMouseUp = { [weak self] in self?.handleMouseUp($0) }
        root.onRightMouseDown = { [weak self] in self?.handleRightClick($0) }
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        iconStyleControl.onSelectStyle = { [weak self] in self?.switchIconStyle($0) }
        searchBar.delegate = self
        settingsButton.target = self; settingsButton.action = #selector(settingsClicked)
        viewportView.wantsLayer = true; viewportView.layer?.masksToBounds = true
        pagesTrackView.wantsLayer = true
        searchGridView.isHidden = true
        searchGridView.onActivateTile = { [weak self] t in self?.activateItem(t.item, fromTile: t) }
        pageControl.delegate = self
        emptySearchLabel.font = .systemFont(ofSize: 22, weight: .medium)
        emptySearchLabel.textColor = NSColor(white: 1, alpha: 0.65); emptySearchLabel.alignment = .center; emptySearchLabel.isHidden = true
        toastView.alphaValue = 0

        [iconStyleControl, searchBar, settingsButton, viewportView, pageControl, toastView].forEach(view.addSubview)
        [pagesTrackView, searchGridView, emptySearchLabel].forEach(viewportView.addSubview)
        refreshLocalizedText(); rebuildPages()

        LayoutStore.shared.onLayoutChanged = { [weak self] in self?.handleStoreLayoutChanged() }
        LayoutStore.shared.onNewAppMarksChanged = { [weak self] in self?.refreshIndicators() }
        BadgeMonitor.shared.onUpdate = { [weak self] in self?.refreshIndicators() }
    }

    override func viewDidLayout() { super.viewDidLayout(); layoutAllViews() }

    func layoutAllViews() {
        let w = view.bounds.width, h = view.bounds.height
        guard w > 10, h > 10 else { return }
        let dockInset = (view.window as? LauncherWindow)?.dockBottomInset ?? 0
        let btnSize: CGFloat = 38, gap: CGFloat = 10, side: CGFloat = 12, searchH: CGFloat = 30
        let searchW = min(252, max(210, w * 0.145), max(140, w - 2 * side - 2 * gap - 2 * btnSize))
        let searchX = max(side + btnSize + gap, min(floor((w - searchW) / 2), w - side - btnSize - gap - searchW))
        searchBar.frame = NSRect(x: searchX, y: h - max(22, h * 0.024) - searchH, width: searchW, height: searchH)
        iconStyleControl.frame = NSRect(x: searchBar.frame.minX - gap - btnSize, y: searchBar.frame.midY - btnSize / 2, width: btnSize, height: btnSize)
        settingsButton.frame = NSRect(x: searchBar.frame.maxX + gap, y: searchBar.frame.midY - btnSize / 2, width: btnSize, height: btnSize)

        let bottomMargin = max(dockInset + 18, h * 0.095)
        pageControl.frame = NSRect(x: 0, y: bottomMargin, width: w, height: 22)
        let vpBottom = pageControl.frame.maxY + max(8, h * 0.012)
        let vpH = max(0, searchBar.frame.minY - max(18, h * 0.022) - vpBottom)
        let widthChanged = viewportView.bounds.width != w
        viewportView.frame = NSRect(x: 0, y: vpBottom, width: w, height: vpH)

        pagesTrackView.frame = NSRect(x: 0, y: 0, width: CGFloat(max(1, pageViews.count)) * w, height: vpH)
        for (i, pv) in pageViews.enumerated() { pv.frame = NSRect(x: CGFloat(i) * w, y: 0, width: w, height: vpH) }
        if widthChanged { goToPage(currentPage, animated: false) }

        searchGridView.frame = viewportView.bounds
        emptySearchLabel.frame = NSRect(x: 40, y: vpH / 2 - 18, width: w - 80, height: 36)
        [activeFolderOverlay, closingFolderOverlay, editPagesOverlay].forEach { $0?.frame = view.bounds }
        toastView.frame = NSRect(x: floor((w - 260) / 2), y: bottomMargin + 36, width: 260, height: 34)
    }

    // MARK: - Lifecycle

    func prepareForShow() {
        goToPage(currentPage, animated: false); clearSearch(silent: true)
        closeFolderOverlay(animated: false); closeEditPagesOverlay(animated: false); selectedIndex = nil
        refreshLocalizedText(); layoutAllViews(); startLiveUpdates()
        view.window?.makeFirstResponder(view)
        LayoutStore.shared.discoverInstalledApps { [weak self] in self?.draggingItem == nil && NSEvent.pressedMouseButtons == 0 }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.view.window?.ignoresMouseEvents == false else { return }
            BadgeMonitor.shared.refreshNotificationBadges(); self.refreshVisibleClocks()
            self.prewarmIconStyle()
        }
    }

    func prepareForHide() {
        iconStylePrewarm?.cancel()
        iconStylePrewarm = nil
        stopLiveUpdates(); cancelActiveDrag()
        pressedSearchTile?.setPressed(false); pressedSearchTile = nil
        clearSearch(silent: true)
        closeFolderOverlay(animated: false); closeEditPagesOverlay(animated: false)
    }

    private func startLiveUpdates() {
        stopLiveUpdates()
        guard LayoutStore.shared.preferences.showLiveIcons else { return }
        liveClockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.refreshVisibleClocks() }
        liveClockTimer?.tolerance = 0.15
    }

    private func refreshVisibleClocks() {
        if isSearching { searchGridView.refreshLiveClocks() }
        else if pageViews.indices.contains(currentPage) { pageViews[currentPage].refreshLiveClocks() }
        activeFolderOverlay?.refreshLiveClocks()
    }

    private func stopLiveUpdates() {
        liveClockTimer?.invalidate(); liveClockTimer = nil
        edgeFlipTimer?.invalidate(); edgeFlipTimer = nil
    }

    // MARK: - Pages & Refresh

    func rebuildPages() {
        let pages = LayoutStore.shared.layout.pages
        while pageViews.count > pages.count { pageViews.removeLast().removeFromSuperview() }
        for (i, page) in pages.enumerated() {
            if pageViews.indices.contains(i) { pageViews[i].setItems(page.items) }
            else {
                let grid = GridPageView(pageIndex: i, items: page.items)
                grid.onActivateTile = { [weak self] t in self?.activateItem(t.item, fromTile: t) }
                pagesTrackView.addSubview(grid); pageViews.append(grid)
            }
        }
        searchIndex = FuzzySearch(apps: LayoutStore.shared.allAppsInLayout())
        applyHiddenFolderIdToPages(); goToPage(currentPage, animated: false)
        pageControl.configure(numberOfPages: pages.count, currentPage: currentPage); layoutAllViews()
    }

    func refreshVisibleAppearances() {
        iconStyleRender?.cancel()
        iconStyleRender = nil
        iconStylePrewarm?.cancel()
        iconStylePrewarm = nil
        refreshLocalizedText(); layoutAllViews()
        pageViews.forEach { $0.refreshAllAppearances() }
        searchGridView.refreshAllAppearances()
        if let fo = activeFolderOverlay, let fresh = LayoutStore.shared.folder(withId: fo.folder.id) {
            fo.reload(folder: fresh); fo.refreshAllAppearances()
        }
        if view.window?.isVisible == true {
            startLiveUpdates()
            prewarmIconStyle()
        }
    }

    private var visibleGrid: GridPageView? {
        if isSearching { return searchGridView }
        return pageViews.indices.contains(currentPage) ? pageViews[currentPage] : nil
    }

    func refreshIconStyle() {
        let style = LayoutStore.shared.preferences.iconStyle
        iconStyleControl.refresh(selectedStyle: style)
        iconStyleRender?.cancel()
        iconStyleRender = nil
        iconStylePrewarm?.cancel()
        iconStylePrewarm = nil

        let visible = visibleGrid
        var tileGroups: [[AppTileView]] = []
        if let folder = activeFolderOverlay { tileGroups.append(folder.tiles) }
        if let visible { tileGroups.append(visible.tiles) }
        tileGroups += (pageViews + [searchGridView]).filter { $0 !== visible }.map(\.tiles)
        let batches = tileGroups.map { tiles in
            tiles.compactMap { tile in tile.iconStyleRequest(style).map { (tile, $0) } }
        }.filter { !$0.isEmpty }
        guard !batches.isEmpty else { return }

        let operation = BlockOperation()
        operation.qualityOfService = .userInitiated
        operation.addExecutionBlock { [weak self, weak operation] in
            guard let operation else { return }
            for batch in batches {
                var artwork: [AppTileView.IconArtwork] = []
                artwork.reserveCapacity(batch.count)
                for (_, request) in batch {
                    guard !operation.isCancelled else { return }
                    artwork.append(autoreleasepool { request.render() })
                }
                DispatchQueue.main.async { [weak self] in
                    guard self?.iconStyleRender === operation else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    for ((tile, request), icon) in zip(batch, artwork) where tile.window != nil {
                        tile.applyPreparedIcon(icon, for: request)
                    }
                    CATransaction.commit()
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.iconStyleRender === operation else { return }
                self.iconStyleRender = nil
                self.prewarmIconStyle()
            }
        }
        iconStyleRender = operation
        iconStyleQueue.addOperation(operation)
    }

    private func prewarmIconStyle() {
        guard iconStyleRender == nil, let window = view.window, window.isVisible, !window.ignoresMouseEvents else { return }
        iconStylePrewarm?.cancel()
        let style: IconStyle = LayoutStore.shared.preferences.iconStyle == .standard ? .clear : .standard
        let requests = visibleGrid?.tiles.compactMap { $0.iconStyleRequest(style) } ?? []
        guard !requests.isEmpty else { return }
        let operation = BlockOperation()
        operation.qualityOfService = .utility
        operation.addExecutionBlock { [weak operation] in
            guard let operation else { return }
            for request in requests {
                guard !operation.isCancelled else { return }
                autoreleasepool { _ = request.render() }
            }
        }
        iconStylePrewarm = operation
        iconStyleQueue.addOperation(operation)
    }

    private func refreshLocalizedText() {
        iconStyleControl.refresh(selectedStyle: LayoutStore.shared.preferences.iconStyle)
        searchBar.refreshLocalizedText(); settingsButton.refreshLocalizedText()
        emptySearchLabel.stringValue = L("No matching apps", "未找到匹配的应用")
        pageControl.refreshLocalizedText()
        activeFolderOverlay?.refreshLocalizedText(); closingFolderOverlay?.refreshLocalizedText(); editPagesOverlay?.refreshLocalizedText()
    }

    private func refreshIndicators() {
        pageViews.forEach { $0.refreshIndicators() }
        if isSearching { searchGridView.refreshIndicators() }
        activeFolderOverlay?.refreshIndicators()
    }

    private func handleStoreLayoutChanged() {
        if draggingItem != nil { cancelActiveDrag() }
        rebuildPages()
        if isSearching { searchBar(searchBar, didChangeText: searchBar.text) }
        if let fo = activeFolderOverlay {
            if let updated = LayoutStore.shared.folder(withId: fo.folder.id) { fo.reload(folder: updated) }
            else { closeFolderOverlay(animated: true) }
        }
        editPagesOverlay?.reload(pages: LayoutStore.shared.layout.pages)
    }

    private func goToPage(_ index: Int, animated: Bool = true, velocity: CGFloat = 0, from position: CGFloat? = nil) {
        let oldPage = currentPage
        currentPage = max(0, min(index, pageViews.count - 1))
        pageControl.setCurrentPage(currentPage); selectedIndex = nil; updateKeyboardSelectionVisual()
        if pageViews.indices.contains(currentPage) {
            pageViews[currentPage].layoutSubtreeIfNeeded(); pageViews[currentPage].refreshLiveClocks()
        }
        pageMotion.move(to: -CGFloat(currentPage) * viewportView.bounds.width, animated: animated, velocity: velocity, from: position)
        if currentPage != oldPage { prewarmIconStyle() }
    }

    func handleScrollWheel(_ event: NSEvent) -> Bool {
        if let folder = activeFolderOverlay { folder.handleScrollWheel(event); return true }
        guard !isSearching, editPagesOverlay == nil, !isDragging else { return false }
        if let dest = pageMotion.destination(for: event, currentPage: currentPage, pageCount: pageViews.count, width: viewportView.bounds.width) {
            goToPage(dest.page, velocity: dest.velocity, from: dest.position)
        }
        return true
    }

    // MARK: - Search

    func searchBar(_ searchBar: SearchBarView, didChangeText text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { clearSearch(silent: false); return }
        if !isSearching { goToPage(currentPage, animated: false) }
        isSearching = true; closeFolderOverlay(animated: false); closeEditPagesOverlay(animated: false)
        searchResults = Array(searchIndex.search(query: trimmed).prefix(LayoutStore.shared.pageCapacity))
        pagesTrackView.isHidden = true; pageControl.isHidden = true
        searchGridView.setItems(searchResults.map(GridItem.app))
        searchGridView.isHidden = searchResults.isEmpty; emptySearchLabel.isHidden = !searchResults.isEmpty
        selectedIndex = searchResults.isEmpty ? nil : 0; updateKeyboardSelectionVisual()
    }

    func searchBarDidSubmit(_ searchBar: SearchBarView) {
        guard isSearching else { return }
        if let idx = selectedIndex, searchResults.indices.contains(idx) { launchApp(searchResults[idx]) }
        else if let first = searchResults.first { launchApp(first) }
    }

    func searchBarDidEscape(_ searchBar: SearchBarView) {
        if !searchBar.text.isEmpty { clearSearch(silent: false); view.window?.makeFirstResponder(view) }
        else { onRequestDismiss?() }
    }

    func searchBar(_ searchBar: SearchBarView, didPressArrowKey keyCode: UInt16) { moveKeyboardSelection(keyCode: keyCode) }

    private func clearSearch(silent: Bool) {
        isSearching = false; searchResults = []
        if !silent || !searchBar.text.isEmpty { searchBar.text = "" }
        searchGridView.setItems([]); searchGridView.isHidden = true
        pressedSearchTile?.setPressed(false); pressedSearchTile = nil
        emptySearchLabel.isHidden = true; pagesTrackView.isHidden = false; pageControl.isHidden = false
        selectedIndex = nil; updateKeyboardSelectionVisual()
    }

    private func launchApp(_ app: AppItem) {
        let url = URL(fileURLWithPath: app.path)
        let config = NSWorkspace.OpenConfiguration(); config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { running, error in
            if running != nil, error == nil { DispatchQueue.main.async { LayoutStore.shared.noteAppOpened(at: url) } }
        }
        onRequestDismiss?()
    }

    // MARK: - Keyboard

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        if isDragging { if event.keyCode == 53 { returnDragToSource() }; return true }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() ?? "" {
            case "z":
                guard activeFolderOverlay?.isEditingTitle != true else { return false }
                if mods.contains(.shift) { performRedo() } else { performUndo() }; return true
            case "e": toggleEditPages(); return true
            case ",": settingsClicked(); return true
            case "f": searchBar.focus(); return true
            case "1": switchIconStyle(.standard); return true
            case "2": switchIconStyle(.clear); return true
            default: return false
            }
        }
        if let overlay = activeFolderOverlay { return overlay.handleKeyDown(event) }

        switch event.keyCode {
        case 53:
            if editPagesOverlay != nil { closeEditPagesOverlay(animated: true) }
            else if isSearching { clearSearch(silent: false) }
            else { onRequestDismiss?() }
            return true
        case 36, 76:
            if let idx = selectedIndex {
                if isSearching, searchResults.indices.contains(idx) { launchApp(searchResults[idx]) }
                else if !isSearching, pageViews.indices.contains(currentPage), pageViews[currentPage].items.indices.contains(idx) {
                    activateItem(pageViews[currentPage].items[idx], fromTile: pageViews[currentPage].tiles[idx])
                }
            }
            return true
        case 116, 121:
            guard !isSearching, editPagesOverlay == nil else { return false }
            goToPage(currentPage + (event.keyCode == 116 ? -1 : 1)); return true
        case 123, 124, 125, 126:
            guard editPagesOverlay == nil else { return false }
            moveKeyboardSelection(keyCode: event.keyCode); return true
        default:
            if editPagesOverlay == nil, !mods.contains(.control), let chars = event.charactersIgnoringModifiers,
               chars.unicodeScalars.contains(where: { CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols).contains($0) }) {
                searchBar.beginTyping(with: event); return true
            }
            return false
        }
    }

    private func moveKeyboardSelection(keyCode: UInt16) {
        let grid = isSearching ? searchGridView : (pageViews.indices.contains(currentPage) ? pageViews[currentPage] : nil)
        guard let grid, !grid.tiles.isEmpty else { return }
        let count = grid.tiles.count, cols = grid.metrics.columns, cur = selectedIndex ?? -1
        switch keyCode {
        case 124:
            if cur < 0 { selectedIndex = 0 }
            else if cur + 1 < count { selectedIndex = cur + 1 }
            else if !isSearching && currentPage + 1 < pageViews.count { goToPage(currentPage + 1); selectedIndex = 0 }
        case 123:
            if cur < 0 { selectedIndex = 0 }
            else if cur - 1 >= 0 { selectedIndex = cur - 1 }
            else if !isSearching && currentPage > 0 { goToPage(currentPage - 1); selectedIndex = max(0, pageViews[currentPage].tiles.count - 1) }
        case 125:
            if cur < 0 { selectedIndex = 0 }
            else if (cur / cols + 1) * cols < count { selectedIndex = min(cur + cols, count - 1) }
            else if isSearching && cur + 1 < count { selectedIndex = cur + 1 }
        case 126:
            if cur < 0 { selectedIndex = 0 }
            else if cur - cols >= 0 { selectedIndex = cur - cols }
            else if isSearching && cur > 0 { selectedIndex = cur - 1 }
        default: break
        }
        updateKeyboardSelectionVisual()
    }

    private func updateKeyboardSelectionVisual() {
        let grid = isSearching ? searchGridView : (pageViews.indices.contains(currentPage) ? pageViews[currentPage] : nil)
        let next = grid.flatMap { g in selectedIndex.flatMap { g.tiles.indices.contains($0) ? g.tiles[$0] : nil } }
        guard keyboardSelectedTile !== next else { return }
        keyboardSelectedTile?.isKeyboardSelected = false; next?.isKeyboardSelected = true; keyboardSelectedTile = next
    }

    private func tileOnVisiblePage(at point: NSPoint) -> AppTileView? {
        guard let (grid, pt) = gridPoint(at: point) else { return nil }
        return grid.tile(at: pt)
    }

    // MARK: - Pointer & Drag-and-Drop

    private func handleMouseDown(_ event: NSEvent) {
        if event.modifierFlags.contains(.control) { handleRightClick(event); return }
        if activeFolderOverlay != nil || editPagesOverlay != nil { return }
        let pt = view.convert(event.locationInWindow, from: nil)
        if searchBar.frame.contains(pt) || pageControl.frame.contains(pt)
            || (!iconStyleControl.isHidden && iconStyleControl.frame.contains(pt))
            || (!settingsButton.isHidden && settingsButton.frame.contains(pt)) { return }

        if isSearching {
            if !searchGridView.isHidden, let t = searchGridView.tile(at: searchGridView.convert(event.locationInWindow, from: nil)) {
                pressedSearchTile = t; t.setPressed(true)
            } else { onRequestDismiss?() }
            return
        }
        if let t = tileOnVisiblePage(at: event.locationInWindow) {
            selectedIndex = nil; updateKeyboardSelectionVisual()
            dragStartPoint = pt; draggingSourcePage = t.pageIndex; draggingSourceIndex = t.itemIndex
            draggingItem = t.item; isDragging = false; t.setPressed(true)
        } else { onRequestDismiss?() }
    }

    private func handleMouseDragged(_ event: NSEvent) {
        if let t = pressedSearchTile {
            t.setPressed(searchGridView.tile(at: searchGridView.convert(event.locationInWindow, from: nil)) === t); return
        }
        guard let start = dragStartPoint, let srcPage = draggingSourcePage, let srcIdx = draggingSourceIndex, let item = draggingItem else { return }
        let pt = view.convert(event.locationInWindow, from: nil)
        if !isDragging && hypot(pt.x - start.x, pt.y - start.y) > 8 {
            guard let window = view.window, pageViews.indices.contains(srcPage), pageViews[srcPage].tiles.indices.contains(srcIdx),
                  pageViews[srcPage].items[srcIdx].id == item.id else { cancelActiveDrag(); return }
            isDragging = true
            let srcTile = pageViews[srcPage].tiles[srcIdx]; srcTile.setPressed(false)
            pageViews[srcPage].hiddenDragIndex = srcIdx
            let srcRect = visualIconRect(for: srcTile)
            let ghost = DraggedIconView(image: srcTile.makeDragImage(), frame: srcRect,
                                        grabPoint: NSPoint(x: start.x - srcRect.minX, y: start.y - srcRect.minY))
            view.addSubview(ghost); floatingIconView = ghost
            if case .app = item { prepareFolderPreviews(on: pageViews[srcPage]) }
            monitorDragEvents(in: window)
        }
        continueDrag(at: event.locationInWindow)
    }

    private func continueDrag(at loc: NSPoint) {
        guard isDragging, let ghost = floatingIconView else { return }
        let pt = view.convert(loc, from: nil)
        if let prev = dragStartPoint { ghost.frame.origin.x += pt.x - prev.x; ghost.frame.origin.y += pt.y - prev.y }
        dragStartPoint = pt; dragLocationInWindow = loc

        let drop = gridDrop(at: loc)
        if case let (grid, .folderTarget(idx))? = drop, grid.items.indices.contains(idx) {
            cancelEdgeFlip(); cancelGridPreview(); clearGridDropPreviews(except: grid)
            grid.highlightedFolderTargetIndex = idx
            let target = grid.tiles[idx]
            if folderDropPreviewTile !== target {
                clearFolderDropPreview()
                if case .folder(let f) = target.item {
                    target.previewFolderEnd(reservingSlot: true, excluding: excludedIndex(in: f))
                    folderDropPreviewTile = target
                }
            }
            return
        }

        clearFolderDropPreview()
        if pt.x < 68, pt.x >= 0, currentPage > 0, gridPoint(at: loc) != nil { scheduleEdgeFlip(direction: -1) }
        else if pt.x > view.bounds.width - 68, pt.x < view.bounds.width, (!hasTemporaryDragPage || currentPage < pageViews.count - 1),
                gridPoint(at: loc) != nil { scheduleEdgeFlip(direction: 1) }
        else { cancelEdgeFlip() }

        guard case let (grid, .insertAt(idx))? = drop else { cancelGridPreview(); clearGridDropPreviews(); return }
        clearGridDropPreviews(except: grid); grid.highlightedFolderTargetIndex = nil
        scheduleGridPreview(on: grid, index: idx)
    }

    private func excludedIndex(in folder: FolderItem) -> Int? { draggingSourceFolder == folder.id ? draggingSourceIndex : nil }

    private func prepareFolderPreviews(on grid: GridPageView) {
        guard case .app = draggingItem else { return }
        for t in grid.tiles { if case .folder(let f) = t.item { t.previewFolderEnd(reservingSlot: false, excluding: excludedIndex(in: f)) } }
    }

    private func clearFolderDropPreview() {
        if let t = folderDropPreviewTile, case .folder(let f) = t.item { t.previewFolderEnd(reservingSlot: false, excluding: excludedIndex(in: f)) }
        folderDropPreviewTile = nil
    }

    private func gridPoint(at loc: NSPoint) -> (GridPageView, NSPoint)? {
        let pt = viewportView.convert(loc, from: nil), w = viewportView.bounds.width
        guard w > 0, viewportView.bounds.contains(pt) else { return nil }
        let trackX = pt.x - pageMotion.offset, page = Int(floor(trackX / w))
        guard pageViews.indices.contains(page) else { return nil }
        return (pageViews[page], NSPoint(x: trackX - CGFloat(page) * w, y: pt.y))
    }

    private func gridDrop(at loc: NSPoint) -> (GridPageView, GridPageView.DropIntent)? {
        guard let (grid, pt) = gridPoint(at: loc), let draggingItem else { return nil }
        let isFolder: Bool; if case .folder = draggingItem { isFolder = true } else { isFolder = false }
        return grid.dropIntent(at: pt, draggingIsFolder: isFolder).map { (grid, $0) }
    }

    private func clearGridDropPreviews(except active: GridPageView? = nil) {
        for g in pageViews where g !== active { g.highlightedFolderTargetIndex = nil; g.previewInsertIndex = nil }
    }

    private func scheduleGridPreview(on grid: GridPageView, index: Int) {
        if pendingGridPreview?.page == grid.pageIndex, pendingGridPreview?.index == index { return }
        cancelGridPreview()
        guard grid.previewInsertIndex != index else { return }
        pendingGridPreview = (grid.pageIndex, index)
        let timer = Timer(timeInterval: 0.14, repeats: false) { [weak self, weak grid] _ in
            guard let self else { return }
            self.cancelGridPreview()
            guard let grid, let loc = self.dragLocationInWindow,
                  case let (target, .insertAt(cur))? = self.gridDrop(at: loc), target === grid, cur == index else { return }
            grid.previewInsertIndex = index
        }
        gridPreviewTimer = timer; RunLoop.main.add(timer, forMode: .common)
    }

    private func cancelGridPreview() { gridPreviewTimer?.invalidate(); gridPreviewTimer = nil; pendingGridPreview = nil }

    private func handleMouseUp(_ event: NSEvent) {
        cancelEdgeFlip()
        if let t = pressedSearchTile {
            pressedSearchTile = nil; t.setPressed(false)
            if isSearching, searchGridView.tile(at: searchGridView.convert(event.locationInWindow, from: nil)) === t,
               case .app(let app) = t.item { launchApp(app) }
            return
        }
        guard let srcPage = draggingSourcePage, let srcIdx = draggingSourceIndex, let item = draggingItem else { cancelActiveDrag(); return }
        if !isDragging {
            let srcTile = pageViews.indices.contains(srcPage) && pageViews[srcPage].tiles.indices.contains(srcIdx) ? pageViews[srcPage].tiles[srcIdx] : nil
            srcTile?.setPressed(false); cancelActiveDrag()
            if let srcTile, tileOnVisiblePage(at: event.locationInWindow) === srcTile { activateItem(item, fromTile: srcTile) }
            return
        }
        finishDrag(at: event.locationInWindow, item: item, sourcePage: srcPage, sourceIndex: srcIdx)
    }

    private func finishDrag(at loc: NSPoint, item: GridItem, sourcePage: Int, sourceIndex: Int) {
        let source: LayoutStore.AppDragSource = draggingSourceFolder.map { .folder(id: $0, index: sourceIndex) } ?? .grid(page: sourcePage, index: sourceIndex)
        let wasInFolder = draggingSourceFolder != nil
        var targetPage: Int?
        guard let drop = gridDestination(at: loc, targetPage: &targetPage) else { returnDragToSource(); return }
        let srcRect = dragSourceRect(), ghost = takeFloatingIcon()
        cancelActiveDrag()
        let store = LayoutStore.shared
        switch item {
        case .app(let app):
            guard store.dropApp(app, from: source, at: drop) else { ghost?.land(in: srcRect); return }
            switch drop {
            case .newFolder: showToast(L("Folder created", "文件夹已创建"))
            case .folder(let id, _):
                if case .folder(let srcID, _) = source, srcID == id { break }
                showToast(L("Added to folder", "已添加到文件夹"))
            case .grid: if wasInFolder { showToast(L("Removed from folder", "已从文件夹移出")) }
            }
        case .folder:
            guard case .grid(let p, let i) = drop, store.layout.pages.indices.contains(sourcePage),
                  store.layout.pages[sourcePage].items.indices.contains(sourceIndex),
                  store.layout.pages[sourcePage].items[sourceIndex].id == item.id,
                  store.moveItem(fromPage: sourcePage, fromIndex: sourceIndex, toPage: p, toIndex: i) else {
                ghost?.land(in: srcRect); return
            }
        }
        if let targetPage, targetPage != currentPage { goToPage(targetPage, animated: false) }
        let tile = pageViews.indices.contains(currentPage) ? pageViews[currentPage].tiles.first { t in
            if t.item.id == item.id { return true }
            if case .app(let app) = item, case .folder(let f) = t.item { return f.apps.contains { $0.id == app.id } }
            return false
        } : nil
        ghost?.land(in: tile.flatMap(drawRectOnCurrentPage(for:)), intoFolder: tile?.item.id != item.id)
    }

    private func drawRectOnCurrentPage(for tile: AppTileView) -> NSRect? {
        guard tile.pageIndex == currentPage else { return nil }
        view.layoutSubtreeIfNeeded(); return visualIconRect(for: tile)
    }

    private func dragSourceRect() -> NSRect? {
        guard pageViews.indices.contains(currentPage) else { return nil }
        let grid = pageViews[currentPage]
        if let id = draggingSourceFolder { return folderTile(withId: id, preferredPage: currentPage).flatMap { drawRectOnCurrentPage(for: $0.tile) } }
        guard draggingSourcePage == currentPage, let idx = draggingSourceIndex, grid.tiles.indices.contains(idx) else { return nil }
        let slot = grid.metrics.rectForSlot(idx, in: grid.bounds)
        return view.convert(grid.tiles[idx].iconContainer.frame.offsetBy(dx: slot.minX, dy: slot.minY), from: viewportView)
    }

    private func takeFloatingIcon() -> DraggedIconView? { defer { floatingIconView = nil }; return floatingIconView }

    private func returnDragToSource() {
        let target = dragSourceRect(), ghost = takeFloatingIcon(), toFolder = draggingSourceFolder != nil
        cancelActiveDrag(); ghost?.land(in: target, intoFolder: toFolder)
    }

    private func gridDestination(at pt: NSPoint, targetPage: inout Int?) -> LayoutStore.AppDropDestination? {
        guard let (grid, intent) = gridDrop(at: pt) else { return nil }
        targetPage = grid.pageIndex
        switch intent {
        case .insertAt(let i): return .grid(page: grid.pageIndex, index: i)
        case .folderTarget(let i):
            guard grid.items.indices.contains(i) else { return nil }
            switch grid.items[i] {
            case .app: return .newFolder(page: grid.pageIndex, index: i)
            case .folder(let f): return .folder(id: f.id, index: nil)
            }
        }
    }

    private func scheduleEdgeFlip(direction: Int) {
        if edgeFlipDirection == direction && edgeFlipTimer != nil { return }
        cancelEdgeFlip(); edgeFlipDirection = direction
        let timer = Timer(timeInterval: 0.55, repeats: false) { [weak self] _ in
            guard let self, self.isDragging else { return }
            self.cancelEdgeFlip(); self.cancelGridPreview(); self.clearGridDropPreviews()
            let next = self.currentPage + direction
            if self.pageViews.indices.contains(next) {
                self.goToPage(next, animated: true); self.prepareFolderPreviews(on: self.pageViews[next])
            } else if direction > 0, !self.hasTemporaryDragPage {
                let grid = GridPageView(pageIndex: self.pageViews.count, items: [])
                self.pagesTrackView.addSubview(grid); self.pageViews.append(grid); self.hasTemporaryDragPage = true
                self.layoutAllViews(); self.pageControl.configure(numberOfPages: self.pageViews.count, currentPage: self.currentPage)
                self.goToPage(next, animated: true)
            }
        }
        edgeFlipTimer = timer; RunLoop.main.add(timer, forMode: .common)
    }

    private func cancelEdgeFlip() { edgeFlipTimer?.invalidate(); edgeFlipTimer = nil; edgeFlipDirection = 0 }

    private func cancelActiveDrag() {
        cancelEdgeFlip(); cancelGridPreview(); folderDropPreviewTile = nil
        if let m = dragEventMonitor { NSEvent.removeMonitor(m) }; dragEventMonitor = nil
        guard draggingItem != nil else { return }
        if draggingSourceFolder == nil, let p = draggingSourcePage, let i = draggingSourceIndex,
           pageViews.indices.contains(p), pageViews[p].tiles.indices.contains(i) { pageViews[p].tiles[i].setPressed(false) }
        floatingIconView?.removeFromSuperview(); floatingIconView = nil
        for pv in pageViews {
            pv.hiddenDragIndex = nil; pv.previewInsertIndex = nil; pv.highlightedFolderTargetIndex = nil
            pv.tiles.forEach { $0.restoreFolderPreview() }
        }
        dragStartPoint = nil; draggingSourcePage = nil; draggingSourceIndex = nil
        draggingItem = nil; draggingSourceFolder = nil; dragLocationInWindow = nil; isDragging = false
        if hasTemporaryDragPage {
            hasTemporaryDragPage = false; pageViews.removeLast().removeFromSuperview()
            goToPage(currentPage, animated: false); pageControl.configure(numberOfPages: pageViews.count, currentPage: currentPage); layoutAllViews()
        }
    }

    private func visualIconRect(for tile: AppTileView) -> NSRect {
        let ox = pageViews[tile.pageIndex].frame.minX + tile.frame.minX + pageMotion.offset
        return view.convert(tile.iconContainer.frame.offsetBy(dx: ox, dy: tile.frame.minY), from: viewportView)
    }

    private func visualFolderPlateRect(for tile: AppTileView) -> NSRect {
        let ox = pageViews[tile.pageIndex].frame.minX + tile.frame.minX + pageMotion.offset
        return view.convert(tile.visiblePlateFrameInSelf.offsetBy(dx: ox, dy: tile.frame.minY), from: viewportView)
    }

    private func folderTile(withId id: String, preferredPage: Int? = nil) -> (page: Int, tile: AppTileView)? {
        let order = (preferredPage.map { [$0] } ?? []) + pageViews.indices.filter { $0 != preferredPage }
        for p in order where pageViews.indices.contains(p) {
            if let t = pageViews[p].tiles.first(where: { if case .folder(let f) = $0.item { return f.id == id }; return false }) {
                return (p, t)
            }
        }
        return nil
    }

    private func setHiddenFolderId(_ id: String?) { hiddenFolderId = id; applyHiddenFolderIdToPages() }
    private func applyHiddenFolderIdToPages() { pageViews.forEach { $0.hiddenFolderId = hiddenFolderId } }

    private func activateItem(_ item: GridItem, fromTile tile: AppTileView?) {
        switch item {
        case .app(let app): launchApp(app)
        case .folder(let folder):
            let srcRect = tile.map(visualFolderPlateRect(for:))
            if let tile, tile.pageIndex != currentPage { goToPage(tile.pageIndex) }
            else { pageMotion.move(to: -CGFloat(currentPage) * viewportView.bounds.width, animated: true) }
            openFolderOverlay(folder, sourceRect: srcRect)
        }
    }

    // MARK: - Folder Overlay

    private func openFolderOverlay(_ folder: FolderItem, sourceRect: NSRect?) {
        let resolved = sourceRect ?? folderTile(withId: folder.id, preferredPage: currentPage).map { visualFolderPlateRect(for: $0.tile) }
        if let overlay = closingFolderOverlay, overlay.folder.id == folder.id {
            closingFolderOverlay = nil; activeFolderOverlay = overlay; setHiddenFolderId(folder.id)
            updateSettingsButtonVisibility(); animateBackgroundForFolder(open: true, animated: true)
            overlay.sourceRect = resolved; overlay.reload(folder: folder); overlay.animateIn()
            return
        }
        closeFolderOverlay(animated: false)
        let overlay = FolderOverlayView(folder: folder, frame: view.bounds, sourceRect: resolved)
        overlay.delegate = self; view.addSubview(overlay); activeFolderOverlay = overlay
        setHiddenFolderId(folder.id); updateSettingsButtonVisibility()
        animateBackgroundForFolder(open: true, animated: true); overlay.animateIn()
    }

    private func closeFolderOverlay(animated: Bool) {
        if !animated {
            closingFolderOverlay?.removeFromSuperview(); closingFolderOverlay = nil
            if activeFolderOverlay == nil { setHiddenFolderId(nil); animateBackgroundForFolder(open: false, animated: false) }
        }
        guard let overlay = activeFolderOverlay else { return }
        activeFolderOverlay = nil; updateSettingsButtonVisibility()
        animateBackgroundForFolder(open: false, animated: animated)
        if let match = folderTile(withId: overlay.folder.id, preferredPage: currentPage) {
            overlay.sourceRect = visualFolderPlateRect(for: match.tile)
        }
        if animated {
            closingFolderOverlay = overlay
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self, weak overlay] in
                guard let self, let overlay, self.closingFolderOverlay === overlay, self.activeFolderOverlay == nil else { return }
                self.setHiddenFolderId(nil)
            }
            overlay.dismiss(animated: true) { [weak self, weak overlay] in
                guard let self, let overlay, self.closingFolderOverlay === overlay else { return }
                self.closingFolderOverlay = nil; overlay.removeFromSuperview()
                if self.activeFolderOverlay == nil { self.setHiddenFolderId(nil) }
            }
        } else {
            overlay.dismiss(animated: false) { overlay.removeFromSuperview() }; setHiddenFolderId(nil)
        }
    }

    private func animateBackgroundForFolder(open: Bool, animated: Bool) {
        let target: Float = open ? 0.16 : 1.0
        let dur: CFTimeInterval = (!animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) ? 0 : 0.28
        let curve = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for layer in [viewportView.layer, searchBar.layer, pageControl.layer].compactMap({ $0 }) {
            if dur > 0 {
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = layer.presentation()?.opacity ?? layer.opacity
                a.toValue = target; a.duration = dur; a.timingFunction = curve
                layer.add(a, forKey: "folderBgFade")
            } else { layer.removeAnimation(forKey: "folderBgFade") }
            layer.opacity = target
        }
        CATransaction.commit()
    }

    func folderOverlayDidRequestClose(_ overlay: FolderOverlayView) { if activeFolderOverlay === overlay { closeFolderOverlay(animated: true) } }
    func folderOverlay(_ overlay: FolderOverlayView, showMenuFor tile: AppTileView, event: NSEvent) { if activeFolderOverlay === overlay { showAppMenu(for: tile, event: event, anchor: overlay) } }
    func folderOverlay(_ overlay: FolderOverlayView, didLaunchApp app: AppItem) { launchApp(app) }
    func folderOverlay(_ overlay: FolderOverlayView, didRenameFolder id: String, to name: String) { LayoutStore.shared.renameFolder(folderId: id, newName: name) }
    func folderOverlay(_ overlay: FolderOverlayView, didReorderAppInFolder id: String, fromIndex: Int, toIndex: Int) { LayoutStore.shared.moveAppWithinFolder(folderId: id, fromIndex: fromIndex, toIndex: toIndex) }

    func folderOverlay(_ overlay: FolderOverlayView, didLiftAppOutAt index: Int, image: NSImage, frameInWindow: NSRect, locationInWindow: NSPoint) {
        guard activeFolderOverlay === overlay, !isDragging, let window = view.window, overlay.folder.apps.indices.contains(index) else { return }
        draggingSourcePage = currentPage; draggingSourceIndex = index; draggingSourceFolder = overlay.folder.id
        draggingItem = .app(overlay.folder.apps[index]); dragStartPoint = view.convert(locationInWindow, from: nil); isDragging = true
        closeFolderOverlay(animated: true)
        let frame = view.convert(frameInWindow, from: nil), pt = view.convert(locationInWindow, from: nil)
        let ghost = DraggedIconView(image: image, frame: frame, grabPoint: NSPoint(x: pt.x - frame.minX, y: pt.y - frame.minY), lift: false)
        if pageViews.indices.contains(currentPage) { prepareFolderPreviews(on: pageViews[currentPage]) }
        view.addSubview(ghost); floatingIconView = ghost
        continueDrag(at: locationInWindow); monitorDragEvents(in: window)
    }

    private func monitorDragEvents(in window: NSWindow) {
        dragEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self, weak window] event in
            guard let self, let window, event.window === window else { return event }
            switch event.type {
            case .leftMouseUp: self.handleMouseUp(event)
            case .leftMouseDragged: self.continueDrag(at: event.locationInWindow)
            case .keyDown: _ = self.handleKeyDown(event)
            default: return event
            }
            return nil
        }
    }

    // MARK: - Edit Pages, Undo & Style

    func toggleEditPages() { if editPagesOverlay != nil { closeEditPagesOverlay(animated: true) } else { openEditPagesOverlay() } }

    private func openEditPagesOverlay() {
        clearSearch(silent: true); closeFolderOverlay(animated: false)
        let overlay = EditPagesOverlayView(frame: view.bounds)
        overlay.delegate = self; overlay.reload(pages: LayoutStore.shared.layout.pages)
        view.addSubview(overlay); editPagesOverlay = overlay; updateSettingsButtonVisibility(); overlay.animateIn()
    }

    private func closeEditPagesOverlay(animated: Bool) {
        guard let overlay = editPagesOverlay else { return }
        editPagesOverlay = nil; updateSettingsButtonVisibility()
        if animated { overlay.animateOut { overlay.removeFromSuperview() } } else { overlay.removeFromSuperview() }
    }

    func pageControl(_ control: PageControlView, didSelectPage index: Int) { goToPage(index, animated: true) }
    func pageControlDidRequestEditPages(_ control: PageControlView) { openEditPagesOverlay() }
    func editPagesDidFinish(_ overlay: EditPagesOverlayView) { closeEditPagesOverlay(animated: true) }
    func editPages(_ overlay: EditPagesOverlayView, didSelectPage index: Int) { closeEditPagesOverlay(animated: true); goToPage(index, animated: true) }
    func editPages(_ overlay: EditPagesOverlayView, didReorderPageFrom from: Int, toIndex to: Int) { LayoutStore.shared.reorderPages(fromIndex: from, toIndex: to); showToast(L("Pages reordered", "页面顺序已更新")) }
    func editPagesDidRequestAddPage(_ overlay: EditPagesOverlayView) { LayoutStore.shared.addEmptyPage(); showToast(L("Page added", "页面已添加")) }
    func editPages(_ overlay: EditPagesOverlayView, didRequestDeletePage index: Int) { LayoutStore.shared.deleteEmptyPage(at: index); showToast(L("Page deleted", "页面已删除")) }

    func performUndo() { if let a = LayoutStore.shared.undo() { let n = localizedUndoAction(a); showToast(L("Undo: \(n)", "撤销：\(n)")) } }
    func performRedo() { if let a = LayoutStore.shared.redo() { let n = localizedUndoAction(a); showToast(L("Redo: \(n)", "重做：\(n)")) } }

    private func localizedUndoAction(_ action: String) -> String {
        let map = ["Move Item": "移动项目", "Remove from Folder": "从文件夹移出", "Create Folder": "创建文件夹",
                   "Add to Folder": "添加到文件夹", "Rename Folder": "重命名文件夹", "Reorder Folder": "调整文件夹内的顺序",
                   "Reorder Pages": "调整页面顺序", "Add Page": "添加页面", "Delete Page": "删除页面", "Reset Layout": "重置布局"]
        return map[action].map { L(action, $0) } ?? action
    }

    private func switchIconStyle(_ style: IconStyle) {
        if LayoutStore.shared.preferences.iconStyle != style { LayoutStore.shared.updatePreferences { $0.iconStyle = style } }
    }

    // MARK: - Context Menu

    private struct AppMenuMove { let app: AppItem; let destination: LayoutStore.AppDropDestination }

    private func appLocation(_ app: AppItem) -> LayoutStore.AppDragSource? {
        for (p, model) in LayoutStore.shared.layout.pages.enumerated() {
            for (i, item) in model.items.enumerated() {
                switch item {
                case .app(let a) where a.id == app.id: return .grid(page: p, index: i)
                case .folder(let f): if let idx = f.apps.firstIndex(where: { $0.id == app.id }) { return .folder(id: f.id, index: idx) }
                default: break
                }
            }
        }
        return nil
    }

    private func appMenuItem(_ title: String, action: Selector, payload: Any) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self; item.representedObject = payload; return item
    }

    private func appMenu(for app: AppItem) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(appMenuItem(L("Open", "打开"), action: #selector(contextOpenApp(_:)), payload: app))
        if let source = appLocation(app) {
            menu.addItem(.separator())
            let moveItem = NSMenuItem(title: L("Move to", "移到"), action: nil, keyEquivalent: "")
            let dests = NSMenu(), pages = LayoutStore.shared.layout.pages
            for p in pages.indices {
                if case .grid(let cur, _) = source, p == cur { continue }
                let idx = min(pages[p].items.count, LayoutStore.shared.pageCapacity - 1)
                dests.addItem(appMenuItem(L("Page \(p + 1)", "第 \(p + 1) 页"), action: #selector(contextMoveApp(_:)),
                                          payload: AppMenuMove(app: app, destination: .grid(page: p, index: idx))))
            }
            dests.addItem(appMenuItem(L("New Page", "新建页面"), action: #selector(contextMoveApp(_:)),
                                      payload: AppMenuMove(app: app, destination: .grid(page: pages.count, index: 0))))
            var names: [(Int, FolderItem)] = []
            for (p, m) in pages.enumerated() {
                for case .folder(let f) in m.items {
                    if case .folder(let cur, _) = source, cur == f.id { continue }
                    names.append((p, f))
                }
            }
            let counts = Dictionary(grouping: names, by: { $0.1.name })
            let foldersMenu = NSMenu()
            for (p, f) in names {
                let title = counts[f.name, default: []].count > 1 ? L("\(f.name) (Page \(p + 1))", "\(f.name)（第 \(p + 1) 页）") : f.name
                foldersMenu.addItem(appMenuItem(title, action: #selector(contextMoveApp(_:)), payload: AppMenuMove(app: app, destination: .folder(id: f.id, index: nil))))
            }
            if foldersMenu.numberOfItems > 0 {
                dests.addItem(.separator())
                let fi = NSMenuItem(title: L("Folders", "文件夹"), action: nil, keyEquivalent: ""); fi.submenu = foldersMenu; dests.addItem(fi)
            }
            moveItem.submenu = dests; menu.addItem(moveItem)
        }
        menu.addItem(.separator())
        menu.addItem(appMenuItem(L("Get Info", "显示简介"), action: #selector(contextGetAppInfo(_:)), payload: app))
        menu.addItem(appMenuItem(L("Reveal in Finder", "在访达中显示"), action: #selector(contextRevealApp(_:)), payload: app))
        return menu
    }

    private func showAppMenu(for tile: AppTileView, event: NSEvent, anchor: NSView) {
        guard case .app(let app) = tile.item else { return }
        tile.setPressed(true); defer { tile.setPressed(false) }
        NSMenu.popUpContextMenu(appMenu(for: app), with: event, for: anchor)
    }

    @objc private func contextOpenApp(_ sender: NSMenuItem) { if let app = sender.representedObject as? AppItem { launchApp(app) } }
    @objc private func contextMoveApp(_ sender: NSMenuItem) {
        guard let move = sender.representedObject as? AppMenuMove, let src = appLocation(move.app),
              LayoutStore.shared.dropApp(move.app, from: src, at: move.destination) else { return }
        if case .grid(let p, _) = move.destination, activeFolderOverlay == nil, !isSearching { goToPage(p) }
        showToast(L("Moved \(move.app.displayTitle)", "已移动 \(move.app.displayTitle)"))
    }
    @objc private func contextRevealApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? AppItem else { return }
        onRequestDismiss?(); NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
    }
    @objc private func contextGetAppInfo(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? AppItem else { return }
        let url = URL(fileURLWithPath: app.path), alert = NSAlert()
        alert.messageText = app.displayTitle; alert.icon = IconRenderer.shared.baseIcon(for: app)
        if let b = Bundle(url: url) {
            let v = b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? b.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            alert.informativeText = [v.map { L("Version \($0)", "版本 \($0)") }, b.bundleIdentifier ?? app.bundleIdentifier].compactMap { $0 }.joined(separator: "\n")
        }
        let loc = NSTextField(wrappingLabelWithString: url.path)
        loc.frame = NSRect(x: 0, y: 0, width: 310, height: 44); loc.isSelectable = true; loc.font = .systemFont(ofSize: 12); loc.textColor = .secondaryLabelColor
        alert.accessoryView = loc; alert.addButton(withTitle: L("Done", "完成")); alert.addButton(withTitle: L("Reveal in Finder", "在访达中显示"))
        onRequestDismiss?()
        DispatchQueue.main.async { if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    }

    private func handleRightClick(_ event: NSEvent) {
        guard !isDragging, activeFolderOverlay == nil, editPagesOverlay == nil else { return }
        let tile = isSearching ? searchGridView.tile(at: searchGridView.convert(event.locationInWindow, from: nil)) : tileOnVisiblePage(at: event.locationInWindow)
        if let tile, case .app = tile.item { showAppMenu(for: tile, event: event, anchor: view) }
    }

    @objc private func settingsClicked() { onRequestOpenSettings?() }

    private func updateSettingsButtonVisibility() {
        let isModal = activeFolderOverlay != nil || editPagesOverlay != nil
        if isModal, view.window?.firstResponder === settingsButton || view.window?.firstResponder === iconStyleControl { view.window?.makeFirstResponder(view) }
        settingsButton.isHidden = isModal; iconStyleControl.isHidden = isModal
    }

    private func showToast(_ text: String) { toastView.show(message: text) }
}

private final class InteractiveRootView: NSView {
    var onKeyDown: ((NSEvent) -> Bool)?
    var onMouseDown, onMouseDragged, onMouseUp, onRightMouseDown: ((NSEvent) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { if onKeyDown?(event) != true { super.keyDown(with: event) } }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { event.modifierFlags.contains(.command) && onKeyDown?(event) == true ? true : super.performKeyEquivalent(with: event) }
    override func mouseDown(with event: NSEvent) { onMouseDown?(event) }
    override func mouseDragged(with event: NSEvent) { onMouseDragged?(event) }
    override func mouseUp(with event: NSEvent) { onMouseUp?(event) }
    override func rightMouseDown(with event: NSEvent) { onRightMouseDown?(event) }
}

private final class ToastHUDView: NSView {
    private let bg = NSVisualEffectView()
    private let label = NSTextField(labelWithString: "")
    private var hideTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer?.cornerRadius = 17; layer?.masksToBounds = true
        layer?.borderWidth = 0.8; layer?.borderColor = NSColor(white: 1, alpha: 0.25).cgColor
        bg.material = .hudWindow; bg.blendingMode = .withinWindow; bg.state = .active
        bg.appearance = NSAppearance(named: .vibrantDark); bg.autoresizingMask = [.width, .height]
        label.font = .systemFont(ofSize: 13, weight: .semibold); label.textColor = .white; label.alignment = .center
        [bg, label].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layout() { super.layout(); bg.frame = bounds; label.frame = NSRect(x: 12, y: 7, width: bounds.width - 24, height: 20) }

    func show(message: String) {
        hideTimer?.invalidate(); label.stringValue = message
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; animator().alphaValue = 1 }
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { [weak self] _ in
            NSAnimationContext.runAnimationGroup { $0.duration = 0.25; self?.animator().alphaValue = 0 }
        }
    }
}
