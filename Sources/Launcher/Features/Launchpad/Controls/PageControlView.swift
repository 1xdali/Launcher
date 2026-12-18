import AppKit

protocol PageControlViewDelegate: AnyObject {
    func pageControl(_ control: PageControlView, didSelectPage index: Int)
    func pageControlDidRequestEditPages(_ control: PageControlView)
}

final class PageControlView: NSView {
    weak var delegate: PageControlViewDelegate?
    private var dotButtons: [PageDotButton] = []
    private let stackView = NSStackView()
    private(set) var numberOfPages = 1
    private(set) var currentPage = 0

    override init(frame: NSRect) { super.init(frame: frame); setup() }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }

    private func setup() {
        wantsLayer = true
        stackView.orientation = .horizontal; stackView.alignment = .centerY; stackView.spacing = 10
        stackView.translatesAutoresizingMaskIntoConstraints = false; addSubview(stackView)
        NSLayoutConstraint.activate([stackView.centerXAnchor.constraint(equalTo: centerXAnchor), stackView.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }

    func configure(numberOfPages: Int, currentPage: Int) {
        self.numberOfPages = max(1, numberOfPages)
        self.currentPage = max(0, min(currentPage, self.numberOfPages - 1))
        stackView.arrangedSubviews.forEach { stackView.removeArrangedSubview($0); $0.removeFromSuperview() }
        dotButtons = (0..<self.numberOfPages).map { i in
            let dot = PageDotButton(index: i)
            dot.target = self; dot.action = #selector(dotClicked(_:)); dot.isSelectedDot = (i == self.currentPage)
            stackView.addArrangedSubview(dot); return dot
        }
    }

    func setCurrentPage(_ index: Int) {
        currentPage = max(0, min(index, numberOfPages - 1))
        for (i, dot) in dotButtons.enumerated() { dot.isSelectedDot = (i == currentPage) }
    }

    func refreshLocalizedText() { dotButtons.forEach { $0.refreshLocalizedText() } }

    @objc private func dotClicked(_ sender: NSButton) {
        guard let dot = sender as? PageDotButton else { return }
        if NSApp.currentEvent?.clickCount == 2 { delegate?.pageControlDidRequestEditPages(self) }
        else { delegate?.pageControl(self, didSelectPage: dot.pageIndex) }
    }
}

private final class PageDotButton: NSButton {
    let pageIndex: Int
    var isSelectedDot = false { didSet { if oldValue != isSelectedDot { updateAppearance() } } }

    init(index: Int) {
        self.pageIndex = index
        super.init(frame: NSRect(x: 0, y: 0, width: 7, height: 7))
        isBordered = false; title = ""; wantsLayer = true; translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: 7), heightAnchor.constraint(equalToConstant: 7)])
        layer?.cornerRadius = 3.5; refreshLocalizedText(); updateAppearance()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshLocalizedText() {
        setAccessibilityLabel(L("Page \(pageIndex + 1)", "第 \(pageIndex + 1) 页"))
        setAccessibilityValue(isSelectedDot ? L("Current page", "当前页") : nil)
    }

    private func updateAppearance() {
        setAccessibilityValue(isSelectedDot ? L("Current page", "当前页") : nil)
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.16
            self.layer?.backgroundColor = (isSelectedDot ? NSColor.white : NSColor(white: 1, alpha: 0.36)).cgColor
        }
    }
}
