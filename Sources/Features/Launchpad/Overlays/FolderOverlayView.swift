import AppKit
import QuartzCore

protocol FolderOverlayViewDelegate: AnyObject {
    func folderOverlayDidRequestClose(_ overlay: FolderOverlayView)
    func folderOverlay(_ overlay: FolderOverlayView, showMenuFor tile: AppTileView, event: NSEvent)
    func folderOverlay(_ overlay: FolderOverlayView, didLaunchApp app: AppItem)
    func folderOverlay(_ overlay: FolderOverlayView, didRenameFolder folderId: String, to newName: String)
    func folderOverlay(_ overlay: FolderOverlayView, didReorderAppInFolder folderId: String, fromIndex: Int, toIndex: Int)
    func folderOverlay(_ overlay: FolderOverlayView, didLiftAppOutAt appIndex: Int,
                       image: NSImage, frameInWindow: NSRect, locationInWindow: NSPoint)
}

final class FolderOverlayView: NSView, NSTextFieldDelegate {
    weak var delegate: FolderOverlayViewDelegate?

    private(set) var folder: FolderItem
    var sourceRect: NSRect?

    private let dimBackdrop = NSView()
    private var isClosing = false
    private var hasLaidOut = false
    private var presentationID = 0
    private let titleContainer = NSView()
    private let titlePillBg = NSView()
    private let titleField = NSTextField()
    private let titleClearBtn = NSButton()
    private(set) var isEditingTitle = false

    private let cardContainer = NSView()
    private let cardGlassFill = NSView()
    private let cardSheenLayer = CAGradientLayer()
    private let pagesViewport = NSView()
    private let pagesTrack = NSView()
    private var dotButtons: [NSButton] = []
    private var pressedDot: NSButton?
    private(set) var tiles: [AppTileView] = []

    private let columns = 3, rows = 3
    private var itemsPerPage: Int { columns * rows }
    private var currentFolderPage = 0
    private var totalFolderPages: Int { max(1, (folder.apps.count + itemsPerPage - 1) / itemsPerPage) }
    private lazy var pageMotion = PageMotion(track: pagesTrack)
    private var scrollStartedInCard = false

    private var dragStartPoint: NSPoint?
    private var draggingIndex: Int?
    private var dragTargetIndex: Int?
    private var floatingIcon: DraggedIconView?
    private var isDragging: Bool { floatingIcon != nil }
    private var lastDragPoint = NSPoint.zero
    private var dragGrabOffset = NSPoint.zero
    private var edgeFlipTimer: Timer?
    private var edgeFlipDirection = 0

    override var acceptsFirstResponder: Bool { true }

    init(folder: FolderItem, frame: NSRect, sourceRect: NSRect? = nil) {
        self.folder = folder; self.sourceRect = sourceRect
        super.init(frame: frame)
        setup(); reload(folder: folder)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setup() {
        wantsLayer = true
        let reduceTrans = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

        dimBackdrop.frame = bounds; dimBackdrop.autoresizingMask = [.width, .height]; dimBackdrop.wantsLayer = true
        dimBackdrop.layer?.backgroundColor = NSColor(white: 0.05, alpha: reduceTrans ? 0.96 : 0.46).cgColor
        addSubview(dimBackdrop)

        titleContainer.wantsLayer = true
        titlePillBg.wantsLayer = true
        titlePillBg.layer?.backgroundColor = (reduceTrans ? NSColor(white: 0.23, alpha: 1) : NSColor(white: 1, alpha: 0.17)).cgColor
        titlePillBg.layer?.borderWidth = 1; titlePillBg.layer?.borderColor = NSColor(white: 1, alpha: 0.45).cgColor
        titlePillBg.layer?.shadowColor = NSColor.black.cgColor; titlePillBg.layer?.shadowOpacity = 0.22
        titlePillBg.layer?.shadowRadius = 14; titlePillBg.layer?.shadowOffset = CGSize(width: 0, height: -4)
        titlePillBg.alphaValue = 0
        titleContainer.addSubview(titlePillBg)

        titleField.isBordered = false; titleField.isBezeled = false; titleField.drawsBackground = false
        titleField.focusRingType = .none; titleField.alignment = .left; titleField.textColor = .white
        titleField.cell?.usesSingleLineMode = true; titleField.cell?.lineBreakMode = .byTruncatingTail
        titleField.cell?.isScrollable = true; titleField.delegate = self; titleField.wantsLayer = true
        titleField.layer?.shadowColor = NSColor.black.cgColor; titleField.layer?.shadowOpacity = 0.45
        titleField.layer?.shadowRadius = 4; titleField.layer?.shadowOffset = CGSize(width: 0, height: -1)
        titleContainer.addSubview(titleField)

        titleClearBtn.isBordered = false; titleClearBtn.contentTintColor = NSColor(white: 1, alpha: 0.78)
        titleClearBtn.target = self; titleClearBtn.action = #selector(clearTitleClicked)
        titleClearBtn.refusesFirstResponder = true; titleClearBtn.isHidden = true
        titleContainer.addSubview(titleClearBtn)

        cardContainer.wantsLayer = true; cardContainer.layer?.masksToBounds = false
        cardContainer.layer?.allowsEdgeAntialiasing = true
        cardContainer.layer?.shadowColor = NSColor.black.cgColor; cardContainer.layer?.shadowOpacity = 0.30
        cardContainer.layer?.shadowRadius = 24; cardContainer.layer?.shadowOffset = CGSize(width: 0, height: -10)
        addSubview(cardContainer)

        cardGlassFill.wantsLayer = true; cardGlassFill.layer?.cornerCurve = .continuous; cardGlassFill.layer?.masksToBounds = true
        if #available(macOS 14.0, *) { cardGlassFill.clipsToBounds = true }
        cardGlassFill.layer?.backgroundColor = (reduceTrans ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.92, alpha: 0.14)).cgColor
        cardGlassFill.layer?.borderWidth = 1; cardGlassFill.layer?.borderColor = NSColor(white: 1, alpha: 0.42).cgColor
        cardSheenLayer.colors = [NSColor(white: 1, alpha: 0.14).cgColor, NSColor(white: 1, alpha: 0.01).cgColor, NSColor(white: 1, alpha: 0.05).cgColor]
        cardSheenLayer.startPoint = CGPoint(x: 0.15, y: 1); cardSheenLayer.endPoint = CGPoint(x: 0.85, y: 0)
        cardGlassFill.layer?.addSublayer(cardSheenLayer)
        cardContainer.addSubview(cardGlassFill)

        pagesViewport.wantsLayer = true; pagesViewport.layer?.masksToBounds = true
        if #available(macOS 14.0, *) { pagesViewport.clipsToBounds = true }
        cardGlassFill.addSubview(pagesViewport)
        pagesTrack.wantsLayer = true; pagesViewport.addSubview(pagesTrack)

        addSubview(titleContainer)
        refreshLocalizedText()
    }

    func refreshLocalizedText() {
        titleField.setAccessibilityLabel(L("Folder name", "文件夹名称"))
        titleClearBtn.setAccessibilityLabel(L("Clear folder name", "清除文件夹名称"))
        dotButtons.forEach(refreshPageDotText)
    }

    func reload(folder: FolderItem) {
        let changed = self.folder.apps != folder.apps || tiles.count != folder.apps.count
        self.folder = folder
        if !isEditingTitle { titleField.stringValue = folder.name }
        guard changed else { return }

        cancelDrag(restoreLayout: false)
        let initialIconSize = computedIconSize(for: bounds.size)
        var reusable = Dictionary(grouping: tiles, by: \.item)
        tiles = folder.apps.enumerated().map { index, app in
            let item = GridItem.app(app)
            let tile = reusable[item]?.popLast() ?? {
                let t = AppTileView(item: item, iconSize: initialIconSize)
                t.asyncIconRender = true
                t.onAccessibilityPress = { [weak self] in if let self, !self.isClosing { self.delegate?.folderOverlay(self, didLaunchApp: app) } }
                pagesTrack.addSubview(t); return t
            }()
            tile.itemIndex = index
            return tile
        }
        reusable.values.forEach { $0.forEach { $0.removeFromSuperview() } }

        currentFolderPage = max(0, min(currentFolderPage, totalFolderPages - 1))
        if dotButtons.count != (totalFolderPages > 1 ? totalFolderPages : 0) { rebuildPageDots() }
        needsLayout = true; layout()
        snapFolderPage(to: currentFolderPage, animated: false)
    }

    private func rebuildPageDots() {
        dotButtons.forEach { $0.removeFromSuperview() }; dotButtons.removeAll(); pressedDot = nil
        guard totalFolderPages > 1 else { return }
        let img = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 7, weight: .regular))
        dotButtons = (0..<totalFolderPages).map { i in
            let dot = NSButton(frame: .zero)
            dot.isBordered = false; dot.title = ""; dot.image = img; dot.imagePosition = .imageOnly
            dot.tag = i; dot.target = self; dot.action = #selector(folderDotClicked(_:))
            refreshPageDotText(dot); cardGlassFill.addSubview(dot); return dot
        }
    }

    private func updatePageDots() {
        for (i, dot) in dotButtons.enumerated() {
            dot.contentTintColor = i == currentFolderPage ? .white : NSColor(white: 1, alpha: 0.55)
            refreshPageDotText(dot)
        }
        tiles.forEach { $0.setAccessibilityElement($0.itemIndex / itemsPerPage == currentFolderPage) }
    }

    private func refreshPageDotText(_ dot: NSButton) {
        let n = dot.tag + 1
        dot.setAccessibilityLabel(L("Folder page \(n)", "文件夹第 \(n) 页"))
        dot.setAccessibilityValue(dot.tag == currentFolderPage ? L("Current page", "当前页") : nil)
    }

    @objc private func folderDotClicked(_ sender: NSButton) {
        guard !isClosing, draggingIndex == nil else { return }
        snapFolderPage(to: sender.tag, animated: true)
    }

    private func computedIconSize(for size: NSSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 82 }
        let portrait = size.height > size.width
        let cardW = floor(min(700, max(320, size.width * (portrait ? 0.63 : 0.30)), max(1, size.width - 40), max(1, size.height * 0.62)))
        let cardH = floor(cardW * 1.035)
        let dotsH = floor(cardW * 0.089), sidePad = floor(cardW * (portrait ? 0.052 : 0.039))
        let vpW = cardW - 2 * sidePad, vpH = cardH - dotsH - floor(cardW * 0.035)
        let showNames = LayoutStore.shared.preferences.showAppNames
        return floor(min((vpW / CGFloat(columns)) * (portrait ? 0.77 : 0.86), (vpH / CGFloat(rows)) * (showNames ? 0.79 : 0.88)))
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        hasLaidOut = true

        let portrait = bounds.height > bounds.width
        let cardW = floor(min(700, max(320, bounds.width * (portrait ? 0.63 : 0.30)), max(1, bounds.width - 40), max(1, bounds.height * 0.62)))
        let cardH = floor(cardW * 1.035)
        let cardX = floor((bounds.width - cardW) / 2)
        let cardY = floor((bounds.height - cardH) / 2 - min(22, bounds.height * 0.02))
        let corner = cardW * 0.155
        cardContainer.frame = NSRect(x: cardX, y: cardY, width: cardW, height: cardH)
        cardContainer.layer?.cornerRadius = corner; cardContainer.layer?.cornerCurve = .continuous
        cardContainer.layer?.shadowPath = CGPath(roundedRect: cardContainer.bounds, cornerWidth: corner, cornerHeight: corner, transform: nil)
        cardGlassFill.frame = cardContainer.bounds; cardGlassFill.layer?.cornerRadius = corner
        cardSheenLayer.frame = cardGlassFill.bounds

        let font = NSFont.systemFont(ofSize: min(64, cardW * (portrait ? 0.093 : 0.108)).rounded(), weight: .bold)
        if titleField.font != font { titleField.font = font }
        let pillH = floor(cardW * 0.182), overhang = cardW * 0.02
        titleContainer.frame = NSRect(x: cardX - overhang, y: cardContainer.frame.maxY + floor(cardW * (portrait ? 0.045 : 0.074)),
                                      width: cardW + 2 * overhang, height: pillH)
        titlePillBg.frame = titleContainer.bounds; titlePillBg.layer?.cornerRadius = pillH / 2
        let inset = floor(cardW * 0.104), clearSide = floor(pillH * 0.50)
        let clearX = titleContainer.bounds.width - inset * 0.74 - clearSide
        let textH = ceil(font.ascender - font.descender + font.leading + 4)
        titleField.frame = NSRect(x: inset, y: floor((pillH - textH) / 2), width: max(1, floor(clearX - inset - 8)), height: textH)
        titleClearBtn.frame = NSRect(x: clearX, y: floor((pillH - clearSide) / 2), width: clearSide, height: clearSide)
        titleClearBtn.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: max(10, clearSide * 0.64), weight: .semibold))

        let dotsH = floor(cardW * 0.089), sidePad = floor(cardW * (portrait ? 0.052 : 0.039))
        let prevW = pagesViewport.bounds.width
        pagesViewport.frame = NSRect(x: sidePad, y: dotsH, width: cardW - 2 * sidePad, height: cardH - dotsH - floor(cardW * 0.035))
        let vpW = pagesViewport.bounds.width, vpH = pagesViewport.bounds.height
        pagesTrack.frame = NSRect(x: 0, y: 0, width: vpW * CGFloat(totalFolderPages), height: vpH)

        let showNames = LayoutStore.shared.preferences.showAppNames
        let iconSide = floor(min((vpW / CGFloat(columns)) * (portrait ? 0.77 : 0.86), (vpH / CGFloat(rows)) * (showNames ? 0.79 : 0.88)))
        tiles.forEach { $0.updateIconSize(iconSide) }
        layoutTiles(animated: false)

        let dotW = max(1, min(24, (cardW - 12) / CGFloat(max(1, dotButtons.count))))
        let dotsX = (cardW - dotW * CGFloat(dotButtons.count)) / 2
        for (i, dot) in dotButtons.enumerated() {
            dot.frame = NSRect(x: dotsX + CGFloat(i) * dotW, y: max(0, floor(dotsH * 0.66 - 12)), width: dotW, height: 24)
        }
        if prevW != vpW {
            scrollStartedInCard = false
            pageMotion.move(to: -CGFloat(currentFolderPage) * vpW, animated: false)
        }
    }

    private func rectForSlot(_ index: Int) -> NSRect {
        let size = pagesViewport.bounds.size
        let cw = size.width / CGFloat(columns), ch = size.height / CGFloat(rows), local = index % itemsPerPage
        return NSRect(x: CGFloat(index / itemsPerPage) * size.width + CGFloat(local % columns) * cw,
                      y: size.height - CGFloat(local / columns + 1) * ch, width: cw, height: ch)
    }

    private func layoutTiles(animated: Bool) {
        var order = Array(tiles.indices)
        if let src = draggingIndex, let dst = dragTargetIndex, order.indices.contains(src), order.indices.contains(dst), src != dst {
            order.remove(at: src); order.insert(src, at: dst)
        }
        NSAnimationContext.runAnimationGroup { ctx in
            let anim = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ctx.duration = anim ? 0.14 : 0; ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            for (slot, idx) in order.enumerated() {
                let tile = tiles[idx], frame = rectForSlot(slot)
                guard tile.frame != frame else { continue }
                if anim && idx != draggingIndex { tile.animator().frame = frame } else { tile.frame = frame }
            }
        }
    }

    // MARK: - Presentation & Hero Morph

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isClosing else { return nil }
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        if isEditingTitle, titleContainer.frame.contains(local) {
            let tp = titleContainer.convert(local, from: self)
            if titleField.frame.contains(tp) || (!titleClearBtn.isHidden && titleClearBtn.frame.contains(tp)) {
                return titleContainer.hitTest(local) ?? self
            }
        }
        return self
    }

    private func cardPoint(_ local: NSPoint) -> NSPoint {
        let card = cardContainer.frame
        let t = cardContainer.layer?.presentation()?.affineTransform() ?? cardContainer.layer?.affineTransform() ?? .identity
        return NSPoint(x: local.x - card.minX, y: local.y - card.minY).applying(t.inverted())
    }

    private func collapsedCardTransform() -> CATransform3D {
        let card = cardContainer.frame
        guard card.width > 1, card.height > 1 else { return CATransform3DIdentity }
        guard let src = sourceRect, src.width > 1, src.height > 1 else {
            let s: CGFloat = 0.24
            return CATransform3DMakeAffineTransform(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: (1 - s) * card.width / 2, ty: (1 - s) * card.height / 2))
        }
        return CATransform3DMakeAffineTransform(CGAffineTransform(a: max(0.05, src.width / card.width), b: 0, c: 0,
                                                                  d: max(0.05, src.height / card.height),
                                                                  tx: src.minX - card.minX, ty: src.minY - card.minY))
    }

    func animateIn() {
        if !hasLaidOut { layout() }
        let first = presentationID == 0
        isClosing = false
        animatePresentation(showing: true, firstPresentation: first)
        window?.makeFirstResponder(self)
    }

    func dismiss(animated: Bool, completion: @escaping () -> Void) {
        isClosing = true; cancelDrag()
        pressedDot?.highlight(false); pressedDot = nil; scrollStartedInCard = false
        let targetOffset = -CGFloat(currentFolderPage) * pagesViewport.bounds.width
        if abs(pageMotion.offset - targetOffset) > 0.5 { snapFolderPage(to: currentFolderPage, animated: true) }
        endTitleEditing(commit: true, restoreFocus: true)
        if let r = window?.firstResponder as? NSView, r.isDescendant(of: self) { window?.makeFirstResponder(superview) }
        if animated { animatePresentation(showing: false, completion: completion) }
        else { presentationID += 1; completion() }
    }

    private func animatePresentation(showing: Bool, firstPresentation: Bool = false, completion: (() -> Void)? = nil) {
        presentationID += 1
        let id = presentationID
        guard let card = cardContainer.layer else { completion?(); return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let targetOpacity: Float = showing ? 1 : 0
        let curve = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        let dur: CFTimeInterval = reduce ? 0.10 : 0.28
        let addFade: (CALayer, CFTimeInterval) -> Void = { layer, d in
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = firstPresentation ? 0 : (layer.presentation()?.opacity ?? layer.opacity)
            a.toValue = targetOpacity; a.duration = d; a.timingFunction = curve
            layer.opacity = targetOpacity; layer.add(a, forKey: "folderFade")
        }
        let addTransform: (CALayer, CATransform3D, CATransform3D, String) -> Void = { layer, from, to, key in
            let a = CABasicAnimation(keyPath: "transform")
            a.fromValue = NSValue(caTransform3D: from); a.toValue = NSValue(caTransform3D: to)
            a.duration = dur; a.timingFunction = curve
            layer.transform = to; layer.add(a, forKey: key)
        }

        CATransaction.begin(); CATransaction.setDisableActions(true)
        if let completion { CATransaction.setCompletionBlock { [weak self] in if self?.presentationID == id { completion() } } }

        if let dl = dimBackdrop.layer { addFade(dl, dur) }

        if let tl = titleContainer.layer {
            addFade(tl, reduce ? 0.10 : dur * 0.80)
            if !reduce {
                let collapsed = CATransform3DMakeTranslation(0, -14, 0)
                let from = firstPresentation ? collapsed : (tl.presentation()?.transform ?? tl.transform)
                addTransform(tl, from, showing ? CATransform3DIdentity : collapsed, "titleSlide")
            } else { tl.removeAnimation(forKey: "titleSlide"); tl.transform = CATransform3DIdentity }
        }

        if !reduce {
            let collapsed = collapsedCardTransform()
            let fromT = firstPresentation ? collapsed : (card.presentation()?.transform ?? card.transform)
            addTransform(card, fromT, showing ? CATransform3DIdentity : collapsed, "folderZoom")
            if showing {
                if sourceRect != nil { card.removeAnimation(forKey: "folderFade"); card.opacity = 1 } else { addFade(card, dur) }
            } else if sourceRect != nil {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = card.presentation()?.opacity ?? card.opacity; fade.toValue = 0
                fade.beginTime = CACurrentMediaTime() + dur * 0.62
                fade.duration = dur * 0.38; fade.fillMode = .backwards; fade.timingFunction = curve
                card.opacity = 0; card.add(fade, forKey: "folderFade")
            } else { addFade(card, dur) }
        } else {
            addFade(card, 0.10); card.removeAnimation(forKey: "folderZoom"); card.transform = CATransform3DIdentity
        }
        CATransaction.commit()
    }

    // MARK: - Title Editing

    private func beginTitleEditing() {
        guard !isEditingTitle else { window?.makeFirstResponder(titleField); return }
        titleField.selectText(nil)
        if titleField.currentEditor() != nil { showTitleEditor() }
    }

    private func showTitleEditor() {
        guard !isEditingTitle else { return }
        isEditingTitle = true; titleClearBtn.isHidden = titleField.stringValue.isEmpty
        NSAnimationContext.runAnimationGroup {
            $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
            titlePillBg.animator().alphaValue = 1
        }
    }

    private func endTitleEditing(commit: Bool, restoreFocus: Bool) {
        guard isEditingTitle else { return }
        let trimmed = (titleField.currentEditor()?.string ?? titleField.stringValue).trimmingCharacters(in: .whitespacesAndNewlines)
        let name = commit && !trimmed.isEmpty ? trimmed : folder.name
        isEditingTitle = false
        if restoreFocus, titleField.currentEditor() != nil { window?.makeFirstResponder(self) }
        titleField.stringValue = name; titleClearBtn.isHidden = true
        NSAnimationContext.runAnimationGroup {
            $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.14
            titlePillBg.animator().alphaValue = 0
        }
        if name != folder.name { delegate?.folderOverlay(self, didRenameFolder: folder.id, to: name) }
    }

    @objc private func clearTitleClicked() {
        guard isEditingTitle, let editor = titleField.currentEditor() as? NSTextView else { return }
        editor.insertText("", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
    }

    func controlTextDidBeginEditing(_ obj: Notification) { showTitleEditor() }
    func controlTextDidChange(_ obj: Notification) { if let e = titleField.currentEditor() { titleClearBtn.isHidden = e.string.isEmpty } }
    func controlTextDidEndEditing(_ obj: Notification) { endTitleEditing(commit: true, restoreFocus: false) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        guard sel == #selector(NSResponder.insertNewline(_:)) || sel == #selector(NSResponder.cancelOperation(_:)) else { return false }
        endTitleEditing(commit: sel == #selector(NSResponder.insertNewline(_:)), restoreFocus: true)
        return true
    }

    func refreshAllAppearances() {
        tiles.forEach { $0.refreshAppearance() }; needsLayout = true
        if bounds.width > 10, bounds.height > 10 { layoutSubtreeIfNeeded(); pagesTrack.layoutSubtreeIfNeeded() }
    }
    func refreshIndicators() { tiles.forEach { $0.refreshIndicators() } }
    func refreshLiveClocks() { tiles.forEach { $0.refreshLiveClockIfNeeded() } }

    // MARK: - Paging & Input

    func handleScrollWheel(_ event: NSEvent) {
        guard draggingIndex == nil, event.momentumPhase.isEmpty else { return }
        let inside = cardContainer.bounds.contains(cardPoint(convert(event.locationInWindow, from: nil)))
        if event.hasPreciseScrollingDeltas, !event.phase.isEmpty {
            if event.phase.contains(.began) { scrollStartedInCard = inside }
            guard scrollStartedInCard else { return }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { scrollStartedInCard = false }
        } else if !inside { return }
        if let dest = pageMotion.destination(for: event, currentPage: currentFolderPage, pageCount: totalFolderPages, width: pagesViewport.bounds.width) {
            snapFolderPage(to: dest.page, animated: true, velocity: dest.velocity, from: dest.position)
        }
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53:
            if isEditingTitle { endTitleEditing(commit: false, restoreFocus: true) }
            else if draggingIndex != nil {
                let src = draggingIndex, ghost = floatingIcon; floatingIcon = nil
                cancelDrag(); snapFolderPage(to: currentFolderPage, animated: true)
                ghost?.land(in: src.flatMap(iconRectForCurrentPage(at:)))
            } else { delegate?.folderOverlayDidRequestClose(self) }
            return true
        case 116, 121, 123, 124:
            if draggingIndex == nil { snapFolderPage(to: currentFolderPage + (event.keyCode == 116 || event.keyCode == 123 ? -1 : 1), animated: true) }
            return true
        case 36, 76: beginTitleEditing(); return true
        default: return false
        }
    }

    private func snapFolderPage(to page: Int, animated: Bool, velocity: CGFloat = 0, from position: CGFloat? = nil) {
        currentFolderPage = max(0, min(page, totalFolderPages - 1))
        updatePageDots()
        pageMotion.move(to: -CGFloat(currentFolderPage) * pagesViewport.bounds.width, animated: animated, velocity: velocity, from: position)
    }

    private func tile(at ptInCard: NSPoint) -> AppTileView? {
        let vp = pagesViewport.frame
        guard vp.contains(ptInCard) else { return nil }
        let pt = NSPoint(x: ptInCard.x - vp.minX - pageMotion.offset, y: ptInCard.y - vp.minY)
        return tiles.first { $0.frame.contains(pt) && $0.containsInteractivePoint(NSPoint(x: pt.x - $0.frame.minX, y: pt.y - $0.frame.minY)) }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard !isClosing, draggingIndex == nil, let t = tile(at: cardPoint(convert(event.locationInWindow, from: nil))) else { return }
        delegate?.folderOverlay(self, showMenuFor: t, event: event)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        let pt = convert(event.locationInWindow, from: nil)
        if titleContainer.frame.contains(pt) { beginTitleEditing(); return }
        endTitleEditing(commit: true, restoreFocus: true)
        let inCard = cardPoint(pt)
        guard cardContainer.bounds.contains(inCard) else { delegate?.folderOverlayDidRequestClose(self); return }
        if let dot = dotButtons.first(where: { $0.frame.contains(inCard) }) { pressedDot = dot; dot.highlight(true) }
        else if let t = tile(at: inCard) {
            if scrollStartedInCard { scrollStartedInCard = false; currentFolderPage = t.itemIndex / itemsPerPage; updatePageDots() }
            pageMotion.move(to: pageMotion.offset, animated: false)
            dragStartPoint = pt; draggingIndex = t.itemIndex; t.setPressed(true)
        }
    }

    private func cardVisualBoundsContains(_ pt: NSPoint) -> Bool {
        let b = cardContainer.bounds
        guard b.contains(pt) else { return false }
        let r = cardContainer.layer?.cornerRadius ?? (b.width * 0.155)
        return NSBezierPath(roundedRect: b, xRadius: r, yRadius: r).contains(pt)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartPoint, let idx = draggingIndex else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if !isDragging, hypot(pt.x - start.x, pt.y - start.y) > 8 {
            let t = tiles[idx]; t.setPressed(false)
            let vis = visibleIconRect(for: t, in: t.frame, trackOffset: pageMotion.offset)
            dragGrabOffset = NSPoint(x: start.x - vis.minX, y: start.y - vis.minY)
            let ghost = DraggedIconView(image: t.makeDragImage(), frame: vis, grabPoint: dragGrabOffset)
            t.alphaValue = 0; addSubview(ghost); floatingIcon = ghost
            snapFolderPage(to: idx / itemsPerPage, animated: true)
        }
        guard let ghost = floatingIcon else { return }
        ghost.frame.origin = NSPoint(x: pt.x - dragGrabOffset.x, y: pt.y - dragGrabOffset.y)
        lastDragPoint = pt
        let inCard = cardPoint(pt)
        if let img = ghost.image, !cardVisualBoundsContains(inCard) {
            cancelEdgeFlip()
            delegate?.folderOverlay(self, didLiftAppOutAt: idx, image: img,
                                    frameInWindow: convert(ghost.visibleFrame, to: nil), locationInWindow: event.locationInWindow)
        } else { updateDragPreview(at: inCard) }
    }

    private func visibleIconRect(for tile: AppTileView, in frame: NSRect, trackOffset: CGFloat) -> NSRect {
        let r = tile.iconContainer.frame.offsetBy(dx: frame.minX + pagesViewport.frame.minX + trackOffset, dy: frame.minY + pagesViewport.frame.minY)
        let t = cardContainer.layer?.presentation()?.affineTransform() ?? .identity
        return r.applying(t).offsetBy(dx: cardContainer.frame.minX, dy: cardContainer.frame.minY)
    }

    private func iconRectForCurrentPage(at idx: Int) -> NSRect? {
        guard tiles.indices.contains(idx), idx / itemsPerPage == currentFolderPage else { return nil }
        return visibleIconRect(for: tiles[idx], in: rectForSlot(idx), trackOffset: -CGFloat(currentFolderPage) * pagesViewport.bounds.width)
    }

    private func dropIndex(at ptInCard: NSPoint) -> Int? {
        let vp = pagesViewport.frame
        guard !folder.apps.isEmpty, vp.contains(ptInCard) else { return nil }
        let col = min(columns - 1, Int((ptInCard.x - vp.minX) / (vp.width / CGFloat(columns))))
        let row = min(rows - 1, Int((vp.maxY - ptInCard.y) / (vp.height / CGFloat(rows))))
        return min(folder.apps.count - 1, currentFolderPage * itemsPerPage + row * columns + col)
    }

    private func updateDragPreview(at ptInCard: NSPoint) {
        let target = dropIndex(at: ptInCard)
        if dragTargetIndex != target { dragTargetIndex = target; layoutTiles(animated: true) }
        let cb = cardContainer.bounds, vp = pagesViewport.frame, edge = max(36, min(52, cb.width * 0.115))
        var dir = 0
        if cardVisualBoundsContains(ptInCard), ptInCard.y >= vp.minY, ptInCard.y <= vp.maxY {
            if ptInCard.x <= edge, currentFolderPage > 0 { dir = -1 }
            else if ptInCard.x >= cb.width - edge, currentFolderPage + 1 < totalFolderPages { dir = 1 }
        }
        guard dir != edgeFlipDirection else { return }
        cancelEdgeFlip(); edgeFlipDirection = dir
        guard dir != 0 else { return }
        let next = currentFolderPage + dir
        let timer = Timer(timeInterval: 0.45, repeats: false) { [weak self] _ in
            guard let self, self.isDragging else { return }
            self.cancelEdgeFlip()
            let cur = self.cardPoint(self.lastDragPoint)
            guard self.cardVisualBoundsContains(cur) else { return }
            self.snapFolderPage(to: next, animated: true); self.updateDragPreview(at: cur)
        }
        edgeFlipTimer = timer; RunLoop.main.add(timer, forMode: .common)
    }

    private func cancelDrag(restoreLayout: Bool = true) {
        cancelEdgeFlip()
        if let idx = draggingIndex, tiles.indices.contains(idx) { tiles[idx].setPressed(false); tiles[idx].alphaValue = 1 }
        floatingIcon?.removeFromSuperview(); floatingIcon = nil; draggingIndex = nil; dragStartPoint = nil
        if dragTargetIndex != nil { dragTargetIndex = nil; if restoreLayout { layoutTiles(animated: true) } }
    }

    private func cancelEdgeFlip() { edgeFlipTimer?.invalidate(); edgeFlipTimer = nil; edgeFlipDirection = 0 }

    override func mouseUp(with event: NSEvent) {
        let inCard = cardPoint(convert(event.locationInWindow, from: nil))
        if let dot = pressedDot {
            pressedDot = nil; dot.highlight(false)
            if dot.frame.contains(inCard) { folderDotClicked(dot) }
            return
        }
        guard let idx = draggingIndex, folder.apps.indices.contains(idx) else { return }
        if !isDragging {
            let app = tile(at: inCard)?.itemIndex == idx ? folder.apps[idx] : nil
            cancelDrag(); snapFolderPage(to: currentFolderPage, animated: true)
            if let app { delegate?.folderOverlay(self, didLaunchApp: app) }
            return
        }
        let ghost = floatingIcon; floatingIcon = nil
        if let target = dropIndex(at: inCard), target != idx {
            let dest = iconRectForCurrentPage(at: target)
            cancelDrag(restoreLayout: false)
            delegate?.folderOverlay(self, didReorderAppInFolder: folder.id, fromIndex: idx, toIndex: target)
            ghost?.land(in: dest)
        } else {
            cancelDrag(); ghost?.land(in: iconRectForCurrentPage(at: idx))
        }
    }
}
