import AppKit

protocol EditPagesOverlayViewDelegate: AnyObject {
    func editPagesDidFinish(_ overlay: EditPagesOverlayView)
    func editPages(_ overlay: EditPagesOverlayView, didSelectPage index: Int)
    func editPages(_ overlay: EditPagesOverlayView, didReorderPageFrom fromIndex: Int, toIndex: Int)
    func editPagesDidRequestAddPage(_ overlay: EditPagesOverlayView)
    func editPages(_ overlay: EditPagesOverlayView, didRequestDeletePage index: Int)
}

final class EditPagesOverlayView: NSView {
    weak var delegate: EditPagesOverlayViewDelegate?

    private let headerLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let cardsContainer = NSView()
    private let addPageButton = NSButton()
    private let doneButton = NSButton()
    private var pageCards: [PageThumbnailCard] = []

    private var dragStartPoint: NSPoint?
    private var draggingIndex: Int?
    private var floatingCard: NSView?
    private var isDragging = false

    override init(frame frameRect: NSRect) { super.init(frame: frameRect); setup() }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0, alpha: 0.35).cgColor
        headerLabel.font = .systemFont(ofSize: 28, weight: .bold)
        headerLabel.textColor = .white; headerLabel.alignment = .center
        subtitleLabel.font = .systemFont(ofSize: 13.5)
        subtitleLabel.textColor = NSColor(white: 1, alpha: 0.72); subtitleLabel.alignment = .center
        [headerLabel, subtitleLabel, cardsContainer, addPageButton, doneButton].forEach(addSubview)

        for (btn, filled, sel) in [(addPageButton, false, #selector(addPageClicked)), (doneButton, true, #selector(doneClicked))] {
            btn.isBordered = false; btn.wantsLayer = true
            btn.font = .systemFont(ofSize: 14, weight: .semibold)
            btn.contentTintColor = filled ? .black : .white
            btn.layer?.cornerRadius = 18
            btn.layer?.backgroundColor = NSColor(white: 1, alpha: filled ? 0.92 : 0.18).cgColor
            btn.layer?.borderWidth = 1; btn.layer?.borderColor = NSColor(white: 1, alpha: 0.32).cgColor
            btn.target = self; btn.action = sel
        }
        refreshLocalizedText()
    }

    func refreshLocalizedText() {
        headerLabel.stringValue = L("Edit Pages", "编辑页面")
        subtitleLabel.stringValue = L("Drag to reorder pages. Click a page to switch to it.", "拖动页面可调整顺序，点按页面可跳转。")
        let addTitle = L("Add Page", "添加页面")
        setPillTitle("+ \(addTitle)", on: addPageButton, color: .white)
        addPageButton.setAccessibilityLabel(addTitle)
        setPillTitle(L("Done", "完成"), on: doneButton, color: .black)
        pageCards.forEach { $0.refreshLocalizedText() }
    }

    private func setPillTitle(_ title: String, on button: NSButton, color: NSColor) {
        button.title = title
        button.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: color])
    }

    func reload(pages: [PageModel]) {
        pageCards.forEach { $0.removeFromSuperview() }
        pageCards = pages.enumerated().map { idx, page in
            let card = PageThumbnailCard(pageIndex: idx, page: page, canDelete: pages.count > 1 && page.items.isEmpty)
            card.onDelete = { [weak self] i in if let self { self.delegate?.editPages(self, didRequestDeletePage: i) } }
            cardsContainer.addSubview(card)
            return card
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        headerLabel.frame = NSRect(x: 40, y: h - 78, width: w - 80, height: 36)
        subtitleLabel.frame = NSRect(x: 40, y: h - 104, width: w - 80, height: 22)
        doneButton.frame = NSRect(x: w / 2 + 10, y: 46, width: 112, height: 36)
        addPageButton.frame = NSRect(x: w / 2 - 134, y: 46, width: 124, height: 36)
        cardsContainer.frame = NSRect(x: 60, y: 110, width: w - 120, height: max(200, h - 240))

        guard !pageCards.isEmpty else { return }
        let portrait = h > w, aspect: CGFloat = portrait ? 0.65 : 1.48
        let cols = min(pageCards.count, portrait ? 2 : 4)
        let rows = Int(ceil(Double(pageCards.count) / Double(cols)))
        let gap: CGFloat = 26
        let maxW = min(260, (cardsContainer.bounds.width - gap * CGFloat(cols - 1)) / CGFloat(cols))
        let maxH = min(220, (cardsContainer.bounds.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
        let cardW = min(maxW, maxH * aspect), cardH = cardW / aspect
        let startX = floor((cardsContainer.bounds.width - (CGFloat(cols) * cardW + CGFloat(cols - 1) * gap)) / 2)
        let startY = floor((cardsContainer.bounds.height - (CGFloat(rows) * cardH + CGFloat(rows - 1) * gap)) / 2)
        for (i, card) in pageCards.enumerated() {
            card.frame = NSRect(x: startX + CGFloat(i % cols) * (cardW + gap),
                                y: startY + CGFloat(rows - 1 - i / cols) * (cardH + gap), width: cardW, height: cardH)
        }
    }

    func animateIn() {
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { $0.duration = 0.22; $0.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().alphaValue = 1 }
    }

    func animateOut(completion: @escaping () -> Void) {
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.16; $0.timingFunction = CAMediaTimingFunction(name: .easeIn); animator().alphaValue = 0 }, completionHandler: completion)
    }

    @objc private func doneClicked() { delegate?.editPagesDidFinish(self) }
    @objc private func addPageClicked() { delegate?.editPagesDidRequestAddPage(self) }

    override func mouseDown(with event: NSEvent) {
        let pt = cardsContainer.convert(event.locationInWindow, from: nil)
        if let card = pageCards.first(where: { $0.frame.contains(pt) }) {
            dragStartPoint = convert(event.locationInWindow, from: nil); draggingIndex = card.pageIndex; isDragging = false
        } else { delegate?.editPagesDidFinish(self) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartPoint, let idx = draggingIndex, pageCards.indices.contains(idx) else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if !isDragging && hypot(pt.x - start.x, pt.y - start.y) > 8 {
            isDragging = true
            let card = pageCards[idx]; card.alphaValue = 0.2
            let snap = NSImageView(frame: NSRect(x: pt.x - card.frame.width / 2, y: pt.y - card.frame.height / 2, width: card.frame.width, height: card.frame.height))
            if let rep = card.bitmapImageRepForCachingDisplay(in: card.bounds) {
                card.cacheDisplay(in: card.bounds, to: rep)
                let img = NSImage(size: card.bounds.size); img.addRepresentation(rep); snap.image = img
            }
            snap.wantsLayer = true; snap.layer?.shadowColor = NSColor.black.cgColor; snap.layer?.shadowOpacity = 0.55; snap.layer?.shadowRadius = 18
            addSubview(snap); floatingCard = snap
        }
        if isDragging, let ghost = floatingCard { ghost.frame.origin = NSPoint(x: pt.x - ghost.frame.width / 2, y: pt.y - ghost.frame.height / 2) }
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            if let idx = draggingIndex, pageCards.indices.contains(idx) { pageCards[idx].alphaValue = 1 }
            floatingCard?.removeFromSuperview(); floatingCard = nil; dragStartPoint = nil; draggingIndex = nil; isDragging = false
        }
        guard let idx = draggingIndex, pageCards.indices.contains(idx) else { return }
        if !isDragging { delegate?.editPages(self, didSelectPage: idx); return }
        let pt = cardsContainer.convert(event.locationInWindow, from: nil)
        let target = pageCards.enumerated().min(by: { hypot(pt.x - $0.element.frame.midX, pt.y - $0.element.frame.midY) < hypot(pt.x - $1.element.frame.midX, pt.y - $1.element.frame.midY) })?.offset ?? idx
        if target != idx { delegate?.editPages(self, didReorderPageFrom: idx, toIndex: target) }
    }
}

private final class PageThumbnailCard: NSView {
    let pageIndex: Int
    private let glass = NSVisualEffectView()
    private let pageNumberLabel = NSTextField(labelWithString: "")
    private let deleteButton = NSButton()
    private var miniIcons: [NSImageView] = []
    var onDelete: ((Int) -> Void)?

    init(pageIndex: Int, page: PageModel, canDelete: Bool) {
        self.pageIndex = pageIndex
        super.init(frame: .zero)
        wantsLayer = true
        glass.wantsLayer = true; glass.material = .hudWindow; glass.blendingMode = .withinWindow
        glass.state = .active; glass.appearance = NSAppearance(named: .vibrantDark)
        glass.layer?.cornerRadius = 20; glass.layer?.masksToBounds = true
        glass.layer?.borderWidth = 1.2; glass.layer?.borderColor = NSColor(white: 1, alpha: 0.30).cgColor
        addSubview(glass)

        let prefs = LayoutStore.shared.preferences
        miniIcons = page.items.prefix(prefs.pageCapacity).map { item in
            let iv = NSImageView()
            iv.imageScaling = .scaleProportionallyUpOrDown
            switch item {
            case .app(let app): iv.image = IconRenderer.shared.icon(for: app, style: prefs.iconStyle)
            case .folder(let folder): iv.image = IconRenderer.shared.folderIcon(for: folder, style: prefs.iconStyle)
            }
            glass.addSubview(iv); return iv
        }

        pageNumberLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        pageNumberLabel.textColor = NSColor(white: 1, alpha: 0.85); pageNumberLabel.alignment = .center
        addSubview(pageNumberLabel)
        if canDelete {
            deleteButton.image = NSImage(systemSymbolName: "minus.circle.fill", accessibilityDescription: nil)
            deleteButton.isBordered = false; deleteButton.contentTintColor = .systemRed
            deleteButton.target = self; deleteButton.action = #selector(deleteClicked)
            addSubview(deleteButton)
        }
        refreshLocalizedText()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshLocalizedText() {
        let n = pageIndex + 1
        pageNumberLabel.stringValue = L("Page \(n)", "第 \(n) 页")
        deleteButton.setAccessibilityLabel(L("Delete empty page \(n)", "删除空白页（第 \(n) 页）"))
    }

    override func layout() {
        super.layout()
        glass.frame = NSRect(x: 0, y: 26, width: bounds.width, height: max(40, bounds.height - 26))
        pageNumberLabel.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 20)
        deleteButton.frame = NSRect(x: bounds.width - 26, y: bounds.height - 26, width: 24, height: 24)
        let prefs = LayoutStore.shared.preferences, portrait = bounds.height > bounds.width
        let cols = portrait ? prefs.clampedGridRows : prefs.clampedGridColumns
        let rows = portrait ? prefs.clampedGridColumns : prefs.clampedGridRows
        let pad: CGFloat = 12
        let cellW = (glass.bounds.width - pad * 2) / CGFloat(cols)
        let cellH = (glass.bounds.height - pad * 2) / CGFloat(rows)
        let side = min(cellW, cellH) * 0.72
        for (i, iv) in miniIcons.enumerated() {
            iv.frame = NSRect(x: pad + CGFloat(i % cols) * cellW + (cellW - side) / 2,
                              y: glass.bounds.height - pad - CGFloat(i / cols + 1) * cellH + (cellH - side) / 2,
                              width: side, height: side)
        }
    }

    @objc private func deleteClicked() { onDelete?(pageIndex) }
}
