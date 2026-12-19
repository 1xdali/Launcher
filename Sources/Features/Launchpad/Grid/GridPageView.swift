import AppKit

struct GridMetrics {
    let columns: Int, rows: Int
    let cellWidth: CGFloat, cellHeight: CGFloat, iconSize: CGFloat
    let originX: CGFloat, originY: CGFloat

    static func compute(for bounds: NSRect, showNames: Bool) -> GridMetrics {
        let prefs = LayoutStore.shared.preferences
        let portrait = bounds.height > bounds.width
        let cols = portrait ? prefs.clampedGridRows : prefs.clampedGridColumns
        let rows = portrait ? prefs.clampedGridColumns : prefs.clampedGridRows
        let hInset = max(56, bounds.width * 0.105)
        let cellW = floor(max(200, bounds.width - hInset * 2) / CGFloat(cols))
        let cellH = floor(max(200, bounds.height - 12) / CGFloat(rows))
        let iconSize = min(showNames ? 156 : 168,
                           max(44, floor(min(cellW * (showNames ? 0.72 : 0.78), cellH * (showNames ? 0.78 : 0.84)))))
        return GridMetrics(columns: cols, rows: rows, cellWidth: cellW, cellHeight: cellH, iconSize: iconSize,
                           originX: floor((bounds.width - cellW * CGFloat(cols)) / 2),
                           originY: floor((bounds.height - cellH * CGFloat(rows)) / 2))
    }

    func rectForSlot(_ index: Int, in bounds: NSRect) -> NSRect {
        NSRect(x: originX + CGFloat(index % columns) * cellWidth,
               y: originY + CGFloat(rows - 1 - index / columns) * cellHeight,
               width: cellWidth, height: cellHeight)
    }
}

final class GridPageView: NSView {
    let pageIndex: Int
    private(set) var items: [GridItem] = []
    private(set) var tiles: [AppTileView] = []
    private(set) var metrics: GridMetrics
    private let showsResultNames: Bool
    var onActivateTile: ((AppTileView) -> Void)?
    private var showsNames: Bool { showsResultNames || LayoutStore.shared.preferences.showAppNames }

    var hiddenDragIndex: Int? { didSet { if oldValue != hiddenDragIndex { layoutTiles(animated: true) } } }
    var hiddenFolderId: String? { didSet { if oldValue != hiddenFolderId { updateHiddenTileAlphas() } } }
    var previewInsertIndex: Int? { didSet { if oldValue != previewInsertIndex { layoutTiles(animated: true) } } }
    var highlightedFolderTargetIndex: Int? {
        didSet {
            guard oldValue != highlightedFolderTargetIndex else { return }
            if let oldValue, tiles.indices.contains(oldValue) { tiles[oldValue].isFolderDropTarget = false }
            if let i = highlightedFolderTargetIndex, tiles.indices.contains(i) { tiles[i].isFolderDropTarget = true }
        }
    }

    init(pageIndex: Int, items: [GridItem], showsResultNames: Bool = false) {
        self.pageIndex = pageIndex
        self.showsResultNames = showsResultNames
        self.metrics = GridMetrics.compute(for: NSRect(x: 0, y: 0, width: 1200, height: 700),
                                           showNames: showsResultNames || LayoutStore.shared.preferences.showAppNames)
        super.init(frame: .zero)
        wantsLayer = true
        setItems(items)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setItems(_ newItems: [GridItem]) {
        guard items != newItems else { return }
        var reusable = Dictionary(grouping: tiles, by: \.item)
        items = newItems
        tiles = newItems.enumerated().map { index, item in
            let tile = reusable[item]?.popLast() ?? {
                let t = AppTileView(item: item, iconSize: metrics.iconSize, alwaysShowName: showsResultNames)
                t.onAccessibilityPress = { [weak self, weak t] in if let t { self?.onActivateTile?(t) } }
                addSubview(t)
                return t
            }()
            tile.pageIndex = pageIndex
            tile.itemIndex = index
            tile.isFolderDropTarget = index == highlightedFolderTargetIndex
            return tile
        }
        reusable.values.forEach { $0.forEach { $0.removeFromSuperview() } }
        layoutTiles(animated: false)
    }

    override func layout() {
        super.layout()
        guard bounds.width > 10, bounds.height > 10 else { return }
        metrics = GridMetrics.compute(for: bounds, showNames: showsNames)
        tiles.forEach { $0.updateIconSize(metrics.iconSize) }
        layoutTiles(animated: false)
    }

    private func isTileHidden(_ idx: Int) -> Bool {
        if idx == hiddenDragIndex { return true }
        if let id = hiddenFolderId, tiles.indices.contains(idx), case .folder(let f) = tiles[idx].item, f.id == id { return true }
        return false
    }

    private func updateHiddenTileAlphas() {
        for idx in tiles.indices { tiles[idx].alphaValue = isTileHidden(idx) ? 0 : 1 }
    }

    func layoutTiles(animated: Bool) {
        guard bounds.width > 10, bounds.height > 10 else { return }
        let order = visualOrder
        let apply = {
            for (slot, tileIdx) in order.enumerated() {
                guard let tileIdx else { continue }
                let tile = self.tiles[tileIdx]
                let frame = self.metrics.rectForSlot(slot, in: self.bounds)
                tile.alphaValue = self.isTileHidden(tileIdx) ? 0 : 1
                guard tile.frame != frame else { continue }
                if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { tile.animator().frame = frame }
                else { tile.frame = frame }
            }
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22; ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); apply()
            }
        } else { apply() }
    }

    private var visualOrder: [Int?] {
        var order = tiles.indices.map(Optional.some)
        if let hidden = hiddenDragIndex, order.indices.contains(hidden) {
            order.remove(at: hidden)
            order.insert(hidden, at: max(0, min(previewInsertIndex ?? hidden, order.count)))
        } else if let insert = previewInsertIndex {
            order.insert(nil, at: max(0, min(insert, order.count)))
        }
        return order
    }

    func tile(at pt: NSPoint) -> AppTileView? {
        tiles.first { t in
            t.alphaValue > 0.1 && t.frame.contains(pt)
                && t.containsInteractivePoint(NSPoint(x: pt.x - t.frame.minX, y: pt.y - t.frame.minY))
        }
    }

    enum DropIntent { case folderTarget(index: Int), insertAt(index: Int) }

    func dropIntent(at pt: NSPoint, draggingIsFolder: Bool) -> DropIntent? {
        let gridRect = NSRect(x: metrics.originX, y: metrics.originY,
                              width: CGFloat(metrics.columns) * metrics.cellWidth,
                              height: CGFloat(metrics.rows) * metrics.cellHeight)
        guard gridRect.contains(pt) else { return nil }
        if !draggingIsFolder {
            for (slot, idx) in visualOrder.enumerated() {
                guard let idx, idx != hiddenDragIndex else { continue }
                let frame = metrics.rectForSlot(slot, in: bounds)
                let iconRect = tiles[idx].iconContainer.frame.offsetBy(dx: frame.minX, dy: frame.minY)
                if iconRect.insetBy(dx: iconRect.width * 0.16, dy: iconRect.height * 0.16).contains(pt) {
                    return .folderTarget(index: idx)
                }
            }
        }
        let col = max(0, min(metrics.columns - 1, Int(floor((pt.x - metrics.originX) / metrics.cellWidth))))
        let row = max(0, min(metrics.rows - 1, metrics.rows - 1 - Int(floor((pt.y - metrics.originY) / metrics.cellHeight))))
        let maxSlot = tiles.count - ((hiddenDragIndex.map(tiles.indices.contains) ?? false) ? 1 : 0)
        return .insertAt(index: max(0, min(row * metrics.columns + col, maxSlot)))
    }

    func refreshAllAppearances() {
        metrics = GridMetrics.compute(for: bounds.width > 10 ? bounds : NSRect(x: 0, y: 0, width: 1200, height: 700), showNames: showsNames)
        tiles.forEach { $0.updateIconSize(metrics.iconSize); $0.refreshAppearance() }
        layoutTiles(animated: false)
        needsLayout = true
        if bounds.width > 10, bounds.height > 10 { layoutSubtreeIfNeeded() }
    }

    func refreshIndicators() { tiles.forEach { $0.refreshIndicators() } }
    func refreshLiveClocks() { tiles.forEach { $0.refreshLiveClockIfNeeded() } }
}
