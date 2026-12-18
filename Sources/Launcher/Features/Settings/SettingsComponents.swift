import AppKit
import QuartzCore

// MARK: - CAD Blueprint Design Tokens & Drawing Helpers

enum SettingsDesign {
    struct Palette {
        let dark: Bool
        var wash: NSColor { dark ? NSColor(srgbRed: 0.110, green: 0.120, blue: 0.138, alpha: 0.52) : NSColor(srgbRed: 0.915, green: 0.922, blue: 0.938, alpha: 0.64) }
        var paper: NSColor { dark ? NSColor(srgbRed: 0.090, green: 0.098, blue: 0.112, alpha: 1) : NSColor(white: 0.985, alpha: 1) }
        var cell: NSColor { dark ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 1, alpha: 0.34) }
        var ink: NSColor { dark ? NSColor(srgbRed: 0.925, green: 0.940, blue: 0.965, alpha: 1) : NSColor(srgbRed: 0.100, green: 0.110, blue: 0.125, alpha: 1) }
        var dim: NSColor { dark ? NSColor(white: 1, alpha: 0.64) : NSColor(white: 0, alpha: 0.56) }
        var hairline: NSColor { dark ? NSColor(white: 1, alpha: 0.18) : NSColor(white: 0, alpha: 0.20) }
        var strong: NSColor { dark ? NSColor(white: 1, alpha: 0.38) : NSColor(white: 0, alpha: 0.48) }
        var hover: NSColor { dark ? NSColor(white: 1, alpha: 0.11) : NSColor(white: 1, alpha: 0.52) }
        var subtle: NSColor { dark ? NSColor(white: 1, alpha: 0.04) : NSColor(white: 0, alpha: 0.045) }
        var accent: NSColor { dark ? NSColor(srgbRed: 0.345, green: 0.651, blue: 1, alpha: 1) : NSColor(srgbRed: 0.039, green: 0.400, blue: 0.761, alpha: 1) }
        var red: NSColor { dark ? NSColor(srgbRed: 0.961, green: 0.404, blue: 0.365, alpha: 1) : NSColor(srgbRed: 0.769, green: 0.169, blue: 0.110, alpha: 1) }
        var green: NSColor { dark ? NSColor(srgbRed: 0.278, green: 0.780, blue: 0.467, alpha: 1) : NSColor(srgbRed: 0.118, green: 0.569, blue: 0.294, alpha: 1) }
        var amber: NSColor { dark ? NSColor(srgbRed: 0.953, green: 0.678, blue: 0.259, alpha: 1) : NSColor(srgbRed: 0.761, green: 0.451, blue: 0.047, alpha: 1) }
    }

    static func isDark(_ appearance: NSAppearance) -> Bool { appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    static func palette(for view: NSView) -> Palette { Palette(dark: isDark(view.effectiveAppearance)) }
    static func mono(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont { .monospacedSystemFont(ofSize: size, weight: weight) }
    static func ui(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size, weight: weight) }

    static func drawCentered(_ text: String, in rect: CGRect, font: NSFont, color: NSColor, dy: CGFloat = 0, kern: CGFloat? = nil) {
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if let kern { attrs[.kern] = kern }
        let s = text as NSString, sz = s.size(withAttributes: attrs)
        s.draw(at: NSPoint(x: rect.midX - sz.width / 2, y: rect.midY - sz.height / 2 + dy), withAttributes: attrs)
    }

    static func addHoverTracking(to view: NSView, move: Bool = false) {
        var opts: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect]
        if move { opts.insert(.mouseMoved) }
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: opts, owner: view, userInfo: nil))
    }

    static func strokeLines(_ ctx: CGContext, _ segments: [(CGPoint, CGPoint)], color: NSColor, width: CGFloat = 0.75) {
        ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(width)
        for (a, b) in segments { ctx.move(to: a); ctx.addLine(to: b) }
        ctx.strokePath()
    }
}

struct BlueprintSheetMetrics {
    let sheetRect, previewRect: NSRect
    let splitX, leftSplitY, detailASplitX, rightSplitY1, rightSplitY2: CGFloat

    init(bounds: NSRect) {
        let sheetW = max(600, bounds.width - 36), sheetH = max(480, bounds.height - 62)
        sheetRect = NSRect(x: 18, y: 34, width: sheetW, height: sheetH)
        splitX = floor(sheetW * 0.612)
        leftSplitY = floor(sheetH * 0.635)
        detailASplitX = floor(splitX * 0.440)
        rightSplitY1 = floor(sheetH * 0.375)
        rightSplitY2 = floor(sheetH * 0.718)
        previewRect = NSRect(x: 38, y: 50, width: max(200, splitX - 56), height: max(120, leftSplitY - 182))
    }
}

// MARK: - Sheet & Structural Views

final class SettingsFlippedView: NSView { override var isFlipped: Bool { true } }

final class SettingsInsetBox: NSView {
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.borderWidth = 0.9 }
    required init?(coder: NSCoder) { fatalError() }
    override func updateLayer() {
        let p = SettingsDesign.palette(for: self)
        layer?.backgroundColor = p.subtle.cgColor; layer?.borderColor = p.hairline.cgColor
    }
}

final class SettingsDivider: NSView {
    override var wantsUpdateLayer: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override func updateLayer() { layer?.backgroundColor = SettingsDesign.palette(for: self).hairline.cgColor }
}

final class SettingsPreviewFrameView: NSView {
    private let rim = CALayer()
    override var wantsUpdateLayer: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; layer?.cornerRadius = 2; layer?.masksToBounds = false
        rim.cornerRadius = 2; rim.borderWidth = 1; rim.zPosition = 20; layer?.addSublayer(rim)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateLayer() { rim.borderColor = SettingsDesign.palette(for: self).strong.cgColor }
    override func layout() {
        super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); rim.frame = bounds; CATransaction.commit()
    }
}

final class SettingsSheetSurface: NSView {
    override var isFlipped: Bool { true }
    var onLayout: (() -> Void)?
    var footerLeftText = "" { didSet { needsDisplay = true } }
    var footerRightText = "" { didSet { needsDisplay = true } }

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); onLayout?(); needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        p.wash.setFill(); bounds.fill(using: .sourceOver)
        guard bounds.width > 400, bounds.height > 300, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let m = BlueprintSheetMetrics(bounds: bounds), s = m.sheetRect
        ctx.saveGState()

        ctx.setFillColor(p.hairline.withAlphaComponent(p.dark ? 0.25 : 0.38).cgColor)
        for gx in stride(from: s.minX + 24, to: s.maxX - 4, by: 24) {
            for gy in stride(from: s.minY + 24, to: s.maxY - 4, by: 24) {
                ctx.fill(CGRect(x: gx - 0.5, y: gy - 0.5, width: 1, height: 1))
            }
        }
        ctx.setStrokeColor(p.strong.cgColor); ctx.setLineWidth(1); ctx.stroke(s.insetBy(dx: 0.5, dy: 0.5))

        var ticks: [(CGPoint, CGPoint)] = []
        for i in 1..<4 {
            let tx = floor(s.minX + s.width * CGFloat(i) / 4) + 0.5
            ticks += [(CGPoint(x: tx, y: s.minY), CGPoint(x: tx, y: s.minY + 5)), (CGPoint(x: tx, y: s.maxY), CGPoint(x: tx, y: s.maxY - 5))]
        }
        for i in 1..<3 {
            let ty = floor(s.minY + s.height * CGFloat(i) / 3) + 0.5
            ticks += [(CGPoint(x: s.minX, y: ty), CGPoint(x: s.minX + 5, y: ty)), (CGPoint(x: s.maxX, y: ty), CGPoint(x: s.maxX - 5, y: ty))]
        }
        SettingsDesign.strokeLines(ctx, ticks, color: p.hairline)

        let vx = s.minX + m.splitX + 0.5, ly = s.minY + m.leftSplitY + 0.5, dvx = s.minX + m.detailASplitX + 0.5
        let ry1 = s.minY + m.rightSplitY1 + 0.5, ry2 = s.minY + m.rightSplitY2 + 0.5
        SettingsDesign.strokeLines(ctx, [
            (CGPoint(x: vx, y: s.minY), CGPoint(x: vx, y: s.maxY)),
            (CGPoint(x: s.minX, y: ly), CGPoint(x: vx, y: ly)),
            (CGPoint(x: dvx, y: ly), CGPoint(x: dvx, y: s.maxY)),
            (CGPoint(x: vx, y: ry1), CGPoint(x: s.maxX, y: ry1)),
            (CGPoint(x: vx, y: ry2), CGPoint(x: s.maxX, y: ry2))
        ], color: p.strong.withAlphaComponent(p.dark ? 0.72 : 0.65), width: 1)

        drawDimensions(ctx, m.previewRect.offsetBy(dx: s.minX, dy: s.minY), p)

        let fy = s.maxY + 7
        (footerLeftText as NSString).draw(at: NSPoint(x: s.minX, y: fy), withAttributes: [.font: SettingsDesign.mono(9.5, weight: .medium), .foregroundColor: p.dim])
        let rAttrs: [NSAttributedString.Key: Any] = [.font: SettingsDesign.ui(10.5, weight: .semibold), .foregroundColor: p.accent]
        let rStr = footerRightText as NSString
        rStr.draw(at: NSPoint(x: s.maxX - rStr.size(withAttributes: rAttrs).width, y: fy - 1), withAttributes: rAttrs)
        ctx.restoreGState()
    }

    private func drawDimensions(_ ctx: CGContext, _ pv: NSRect, _ p: SettingsDesign.Palette) {
        let attrs: [NSAttributedString.Key: Any] = [.font: SettingsDesign.mono(8.5, weight: .medium), .foregroundColor: p.dim]
        let topY = floor(pv.minY - 14) + 0.5, leftX = floor(pv.minX - 16) + 0.5
        SettingsDesign.strokeLines(ctx, [
            (CGPoint(x: pv.minX + 0.5, y: pv.minY - 2), CGPoint(x: pv.minX + 0.5, y: topY - 4)),
            (CGPoint(x: pv.maxX - 0.5, y: pv.minY - 2), CGPoint(x: pv.maxX - 0.5, y: topY - 4)),
            (CGPoint(x: pv.minX - 2, y: pv.minY + 0.5), CGPoint(x: leftX - 4, y: pv.minY + 0.5)),
            (CGPoint(x: pv.minX - 2, y: pv.maxY - 0.5), CGPoint(x: leftX - 4, y: pv.maxY - 0.5))
        ], color: p.hairline)

        let wStr = String(format: "%.2f", pv.width) as NSString, wSz = wStr.size(withAttributes: attrs)
        let hStr = String(format: "%.2f", pv.height) as NSString, hSz = hStr.size(withAttributes: attrs)
        let mx = floor(pv.midX), my = floor(pv.midY), wg = ceil(wSz.width / 2) + 6, hg = ceil(hSz.width / 2) + 6
        SettingsDesign.strokeLines(ctx, [
            (CGPoint(x: pv.minX + 1, y: topY), CGPoint(x: mx - wg, y: topY)),
            (CGPoint(x: mx + wg, y: topY), CGPoint(x: pv.maxX - 1, y: topY)),
            (CGPoint(x: leftX, y: pv.minY + 1), CGPoint(x: leftX, y: my - hg)),
            (CGPoint(x: leftX, y: my + hg), CGPoint(x: leftX, y: pv.maxY - 1))
        ], color: p.dim.withAlphaComponent(0.75))

        for (tip, dx, dy) in [(CGPoint(x: pv.minX + 1, y: topY), CGFloat(1), CGFloat(0)), (CGPoint(x: pv.maxX - 1, y: topY), -1, 0),
                              (CGPoint(x: leftX, y: pv.minY + 1), 0, 1), (CGPoint(x: leftX, y: pv.maxY - 1), 0, -1)] {
            let b = CGPoint(x: tip.x + dx * 5.5, y: tip.y + dy * 5.5)
            ctx.setFillColor(p.dim.cgColor); ctx.beginPath(); ctx.move(to: tip)
            ctx.addLine(to: CGPoint(x: b.x - dy * 1.9, y: b.y + dx * 1.9))
            ctx.addLine(to: CGPoint(x: b.x + dy * 1.9, y: b.y - dx * 1.9)); ctx.closePath(); ctx.fillPath()
        }
        wStr.draw(at: NSPoint(x: mx - wSz.width / 2, y: topY - wSz.height / 2 - 0.5), withAttributes: attrs)
        ctx.saveGState(); ctx.translateBy(x: leftX, y: my); ctx.rotate(by: -.pi / 2)
        hStr.draw(at: NSPoint(x: -hSz.width / 2, y: -hSz.height / 2 - 0.5), withAttributes: attrs); ctx.restoreGState()

        let datum = CGRect(x: leftX - 13, y: topY - 7, width: 26, height: 13)
        ctx.setStrokeColor(p.ink.withAlphaComponent(0.6).cgColor); ctx.setLineWidth(0.75); ctx.stroke(datum)
        SettingsDesign.drawCentered("0.00", in: datum, font: SettingsDesign.mono(7.5, weight: .semibold), color: p.ink.withAlphaComponent(0.8))
    }
}

final class SettingsBlueprintHeader: NSView {
    override var isFlipped: Bool { true }
    var tagText: String { didSet { needsDisplay = true } }
    var titleText: String { didSet { needsDisplay = true } }
    var subtitleText: String? { didSet { needsDisplay = true } }

    init(frame: NSRect, tag: String, title: String, subtitle: String? = nil) {
        tagText = tag; titleText = title; subtitleText = subtitle; super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let tagFont = SettingsDesign.mono(9.5, weight: .bold)
        let tagSz = (tagText as NSString).size(withAttributes: [.font: tagFont])
        let box = CGRect(x: 0.5, y: floor((bounds.height - 16) / 2) + 0.5, width: max(18, ceil(tagSz.width) + 8), height: 16)
        ctx.setStrokeColor(p.ink.withAlphaComponent(0.82).cgColor); ctx.setLineWidth(0.9); ctx.stroke(box)
        SettingsDesign.drawCentered(tagText, in: box, font: tagFont, color: p.ink)

        let tAttrs: [NSAttributedString.Key: Any] = [.font: SettingsDesign.ui(11.5, weight: .semibold), .foregroundColor: p.ink]
        let tStr = titleText as NSString, tSz = tStr.size(withAttributes: tAttrs), tX = box.maxX + 8
        tStr.draw(at: NSPoint(x: tX, y: floor((bounds.height - tSz.height) / 2)), withAttributes: tAttrs)

        var endX = bounds.width
        if let sub = subtitleText, !sub.isEmpty {
            let sAttrs: [NSAttributedString.Key: Any] = [.font: SettingsDesign.mono(8.5, weight: .medium), .foregroundColor: p.dim]
            let sStr = sub as NSString, sSz = sStr.size(withAttributes: sAttrs)
            sStr.draw(at: NSPoint(x: bounds.width - sSz.width, y: floor((bounds.height - sSz.height) / 2)), withAttributes: sAttrs)
            endX = bounds.width - sSz.width - 8
        }
        let startX = tX + tSz.width + 8
        if endX > startX + 10 {
            let ly = floor(bounds.height / 2) + 0.5
            SettingsDesign.strokeLines(ctx, [(CGPoint(x: startX, y: ly), CGPoint(x: endX, y: ly))], color: p.hairline)
        }
    }
}

// MARK: - Interactive CAD Controls

final class SettingsIconTogglePill: NSButton {
    override var isFlipped: Bool { true }
    var onToggle: ((Bool) -> Void)?
    private let indexNumber: Int, captionText: String
    private var isHovered = false
    var isOn = false { didSet { guard isOn != oldValue else { return }; setAccessibilityValue(isOn ? 1 : 0); needsDisplay = true } }

    init(index: Int, title: String) {
        indexNumber = index; captionText = title; super.init(frame: .zero)
        self.title = ""; isBordered = false; target = self; action = #selector(toggleClicked)
        setAccessibilityRole(.checkBox); setAccessibilityValue(0); setAccessibilityLabel(title); toolTip = title
        SettingsDesign.addHoverTracking(to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        ctx.setFillColor((isOn ? p.cell : (isHovered ? p.hover : p.subtle)).cgColor); ctx.fill(r)
        if isOn { ctx.setFillColor(p.ink.cgColor); ctx.fill(CGRect(x: r.minX, y: r.minY, width: 3, height: r.height)) }
        ctx.setStrokeColor((isOn ? p.ink.withAlphaComponent(p.dark ? 0.72 : 0.78) : (isHovered ? p.dim : p.hairline)).cgColor)
        ctx.setLineWidth(0.9); ctx.stroke(r)

        let box = CGRect(x: 8.5, y: floor((bounds.height - 14) / 2) + 0.5, width: 14, height: 14)
        if isOn { ctx.setFillColor(p.ink.cgColor); ctx.fill(box) }
        else { ctx.setStrokeColor(p.dim.withAlphaComponent(0.75).cgColor); ctx.setLineWidth(0.75); ctx.stroke(box) }
        SettingsDesign.drawCentered("\(indexNumber)", in: box, font: SettingsDesign.mono(8.5, weight: .bold), color: isOn ? p.paper : p.dim)

        let ind = CGRect(x: bounds.width - 14, y: floor((bounds.height - 7) / 2) + 0.5, width: 7, height: 7)
        if isOn { ctx.setFillColor(p.ink.cgColor); ctx.fill(ind) }
        else { ctx.setStrokeColor(p.dim.withAlphaComponent(0.6).cgColor); ctx.setLineWidth(0.85); ctx.stroke(ind) }

        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: SettingsDesign.ui(11, weight: isOn ? .semibold : .regular), .foregroundColor: isOn ? p.ink : p.dim, .paragraphStyle: para]
        let s = captionText as NSString, lh = s.size(withAttributes: attrs).height
        s.draw(in: NSRect(x: box.maxX + 7, y: floor((bounds.height - lh) / 2), width: max(20, ind.minX - box.maxX - 13), height: lh), withAttributes: attrs)
    }

    override func mouseEntered(with e: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with e: NSEvent) { isHovered = false; needsDisplay = true }
    @objc private func toggleClicked() { isOn.toggle(); onToggle?(isOn) }
}

final class SettingsSpecimenCard: NSButton {
    override var isFlipped: Bool { true }
    var onClick: (() -> Void)?
    private let iconView = NSImageView()
    private let captionText: String, iconSide: CGFloat, stripH: CGFloat, showCrosshair: Bool, prefixSelected: Bool
    private var isSelectedChoice = false, isHovered = false

    init(title: String, iconSide: CGFloat, stripH: CGFloat, showCrosshair: Bool = false, prefixSelected: Bool = false) {
        captionText = title; self.iconSide = iconSide; self.stripH = stripH
        self.showCrosshair = showCrosshair; self.prefixSelected = prefixSelected
        super.init(frame: .zero)
        self.title = ""; isBordered = false; target = self; action = #selector(clicked)
        setAccessibilityRole(.radioButton); setAccessibilityLabel(title); setAccessibilityValue(0); toolTip = title
        iconView.imageScaling = .scaleProportionallyUpOrDown; addSubview(iconView)
        SettingsDesign.addHoverTracking(to: self)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        let topH = bounds.height - stripH - 1
        let y = showCrosshair ? floor((topH - iconSide) / 2) : 7
        iconView.frame = NSRect(x: floor((bounds.width - iconSide) / 2), y: y, width: iconSide, height: iconSide)
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        ctx.setFillColor((isHovered && !isSelectedChoice ? p.hover : p.cell).cgColor); ctx.fill(r)

        if showCrosshair {
            let topH = bounds.height - stripH - 1, cx = floor(bounds.width / 2) + 0.5, cy = floor(topH / 2) + 0.5
            ctx.setLineDash(phase: 0, lengths: [3, 3])
            SettingsDesign.strokeLines(ctx, [(CGPoint(x: 8, y: cy), CGPoint(x: bounds.width - 8, y: cy)),
                                             (CGPoint(x: cx, y: 8), CGPoint(x: cx, y: topH - 8))], color: p.hairline.withAlphaComponent(0.55))
            ctx.setLineDash(phase: 0, lengths: [])
        }
        let bar = CGRect(x: r.minX, y: r.maxY - stripH, width: r.width, height: stripH)
        if isSelectedChoice { ctx.setFillColor(p.ink.cgColor); ctx.fill(bar) }
        else { SettingsDesign.strokeLines(ctx, [(CGPoint(x: bar.minX, y: bar.minY + 0.5), CGPoint(x: bar.maxX, y: bar.minY + 0.5))], color: p.hairline) }

        let font = SettingsDesign.ui(stripH >= 20 ? 11 : 9.5, weight: isSelectedChoice ? .semibold : .medium)
        SettingsDesign.drawCentered(isSelectedChoice && prefixSelected ? "■ " + captionText : captionText, in: bar, font: font, color: isSelectedChoice ? p.paper : p.dim)
        ctx.setStrokeColor((isSelectedChoice ? p.ink : (isHovered ? p.dim : p.hairline)).cgColor)
        ctx.setLineWidth(isSelectedChoice ? 1.25 : 0.9); ctx.stroke(r)
    }

    func update(selected: Bool, image: NSImage? = nil, updateImage: Bool = true) {
        isSelectedChoice = selected; setAccessibilityValue(selected ? 1 : 0)
        if updateImage { iconView.image = image }
        needsDisplay = true
    }

    override func mouseEntered(with e: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with e: NSEvent) { isHovered = false; needsDisplay = true }
    @objc private func clicked() { onClick?() }
}

final class SettingsBlueprintSwitch: NSButton {
    override var isFlipped: Bool { true }
    var onToggle: ((Bool) -> Void)?
    private var isHovered = false
    var isOn = false { didSet { guard isOn != oldValue else { return }; setAccessibilityValue(isOn ? 1 : 0); needsDisplay = true } }
    override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.42; needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame); title = ""; isBordered = false; target = self; action = #selector(clicked)
        setAccessibilityRole(.checkBox); setAccessibilityValue(0); SettingsDesign.addHoverTracking(to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5), hw = floor(r.width / 2)
        let offR = CGRect(x: r.minX, y: r.minY, width: hw, height: r.height)
        let onR = CGRect(x: r.minX + hw, y: r.minY, width: r.width - hw, height: r.height)
        ctx.setFillColor(p.cell.cgColor); ctx.fill(r)
        ctx.setFillColor((isOn ? p.ink : p.subtle).cgColor); ctx.fill(isOn ? onR : offR)
        SettingsDesign.strokeLines(ctx, [(CGPoint(x: offR.maxX + 0.5, y: r.minY), CGPoint(x: offR.maxX + 0.5, y: r.maxY))], color: p.hairline)
        SettingsDesign.drawCentered("OFF", in: offR, font: SettingsDesign.mono(9.5, weight: isOn ? .regular : .bold), color: isOn ? p.dim.withAlphaComponent(0.6) : p.ink)
        SettingsDesign.drawCentered("ON", in: onR, font: SettingsDesign.mono(9.5, weight: isOn ? .bold : .regular), color: isOn ? p.paper : p.dim.withAlphaComponent(0.6))
        ctx.setStrokeColor((isHovered || isOn ? p.ink : p.strong.withAlphaComponent(0.65)).cgColor); ctx.setLineWidth(1); ctx.stroke(r)
    }

    override func mouseEntered(with e: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with e: NSEvent) { isHovered = false; needsDisplay = true }
    @objc private func clicked() { guard isEnabled else { return }; isOn.toggle(); onToggle?(isOn) }
}

final class SettingsSegmentedControl: NSView {
    override var isFlipped: Bool { true }
    var options: [String] = [] { didSet { rebuildSegments() } }
    var selectedIndex = 0 { didSet { updateSelection() } }
    var onSelectIndex: ((Int) -> Void)?
    private var buttons: [NSButton] = []

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }

    private func rebuildSegments() {
        buttons.forEach { $0.removeFromSuperview() }; buttons.removeAll()
        for (i, t) in options.enumerated() {
            let b = NSButton(title: t, target: self, action: #selector(segmentClicked(_:)))
            b.tag = i; b.isBordered = false; b.setAccessibilityRole(.radioButton)
            addSubview(b); buttons.append(b)
        }
        needsLayout = true; updateSelection()
    }

    override func layout() {
        super.layout(); guard !buttons.isEmpty else { return }
        let sw = bounds.width / CGFloat(buttons.count)
        for (i, b) in buttons.enumerated() { b.frame = NSRect(x: floor(CGFloat(i) * sw), y: 0, width: ceil(sw), height: bounds.height) }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        ctx.setFillColor(p.cell.cgColor); ctx.fill(r)
        if !buttons.isEmpty {
            let c = max(0, min(selectedIndex, buttons.count - 1))
            ctx.setFillColor(p.ink.cgColor); ctx.fill(buttons[c].frame.intersection(r))
            let divs = (1..<buttons.count).map { i -> (CGPoint, CGPoint) in
                let x = floor(buttons[i].frame.minX) + 0.5; return (CGPoint(x: x, y: r.minY), CGPoint(x: x, y: r.maxY))
            }
            SettingsDesign.strokeLines(ctx, divs, color: p.hairline)
        }
        ctx.setStrokeColor(p.strong.withAlphaComponent(0.75).cgColor); ctx.setLineWidth(1); ctx.stroke(r)
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateSelection() }

    private func updateSelection() {
        let p = SettingsDesign.palette(for: self), c = max(0, min(selectedIndex, max(0, buttons.count - 1)))
        for (i, b) in buttons.enumerated() {
            let sel = i == c
            b.attributedTitle = NSAttributedString(string: b.title, attributes: [.font: SettingsDesign.ui(11, weight: sel ? .semibold : .regular), .foregroundColor: sel ? p.paper : p.dim])
            b.setAccessibilityValue(sel ? 1 : 0)
        }
        needsDisplay = true
    }

    @objc private func segmentClicked(_ s: NSButton) {
        guard s.tag != selectedIndex else { return }; selectedIndex = s.tag; updateSelection(); onSelectIndex?(s.tag)
    }
}

final class SettingsPillButton: NSButton {
    var onClick: (() -> Void)?
    private let isDestructive: Bool
    private var isHovered = false
    override var title: String { didSet { needsDisplay = true } }
    override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.42; needsDisplay = true } }

    init(frame: NSRect, title: String, isDestructive: Bool = false) {
        self.isDestructive = isDestructive; super.init(frame: frame)
        self.title = title; isBordered = false; target = self; action = #selector(activateButton)
        SettingsDesign.addHoverTracking(to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let fg = isDestructive ? (isHovered ? p.paper : p.red) : (isHovered ? p.paper : p.ink)
        ctx.setFillColor((isHovered ? (isDestructive ? p.red : p.ink) : p.cell).cgColor); ctx.fill(r)
        ctx.setStrokeColor((isDestructive ? p.red : (isHovered ? p.ink : p.strong.withAlphaComponent(0.75))).cgColor)
        ctx.setLineWidth(1); ctx.stroke(r)
        SettingsDesign.drawCentered(title, in: r, font: SettingsDesign.ui(11, weight: .semibold), color: fg)
    }

    override func mouseEntered(with e: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with e: NSEvent) { isHovered = false; needsDisplay = true }
    @objc private func activateButton() { onClick?() }
}

final class SettingsPopUpButton: NSView {
    override var isFlipped: Bool { true }
    var options: [String] = [] { didSet { popup.removeAllItems(); popup.addItems(withTitles: options); syncTitle() } }
    var selectedIndex: Int { get { popup.indexOfSelectedItem } set { popup.selectItem(at: newValue); syncTitle() } }
    var onSelectIndex: ((Int) -> Void)?
    private var displayedText = "", isHovered = false
    private let popup = NSPopUpButton(frame: .zero, pullsDown: false)

    init() {
        super.init(frame: .zero)
        popup.isBordered = false; popup.alphaValue = 0.001; popup.target = self; popup.action = #selector(pickOption)
        addSubview(popup); SettingsDesign.addHoverTracking(to: self)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func setAccessibilityLabel(_ l: String?) { super.setAccessibilityLabel(l); popup.setAccessibilityLabel(l) }
    override func layout() { super.layout(); popup.frame = bounds }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5), divX = r.maxX - 20
        ctx.setFillColor((isHovered ? p.hover : p.cell).cgColor); ctx.fill(r)
        SettingsDesign.strokeLines(ctx, [(CGPoint(x: divX, y: r.minY), CGPoint(x: divX, y: r.maxY))], color: p.hairline)
        let cx = divX + 10, cy = r.midY + 0.5
        ctx.setFillColor(p.dim.cgColor); ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - 3.5, y: cy - 2)); ctx.addLine(to: CGPoint(x: cx + 3.5, y: cy - 2)); ctx.addLine(to: CGPoint(x: cx, y: cy + 2.5))
        ctx.closePath(); ctx.fillPath()
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: SettingsDesign.ui(11, weight: .medium), .foregroundColor: p.ink, .paragraphStyle: para]
        let s = displayedText as NSString, th = s.size(withAttributes: attrs).height
        s.draw(in: NSRect(x: 8, y: floor((bounds.height - th) / 2), width: max(16, divX - 12), height: th), withAttributes: attrs)
        ctx.setStrokeColor((isHovered ? p.ink : p.strong.withAlphaComponent(0.75)).cgColor); ctx.setLineWidth(1); ctx.stroke(r)
    }

    private func syncTitle() { displayedText = popup.titleOfSelectedItem ?? ""; needsDisplay = true }
    override func mouseEntered(with e: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with e: NSEvent) { isHovered = false; needsDisplay = true }
    @objc private func pickOption() { syncTitle(); onSelectIndex?(selectedIndex) }
}

final class SettingsBlueprintStepper: NSView {
    override var isFlipped: Bool { true }
    var range: ClosedRange<Int> = 3...10 { didSet { updateButtons() } }
    var value = 7 {
        didSet {
            let c = min(range.upperBound, max(range.lowerBound, value))
            if c != value { value = c; return }
            updateButtons(); needsDisplay = true
        }
    }
    var onChange: ((Int) -> Void)?
    private let minusBtn = NSButton(), plusBtn = NSButton()
    private var hoveredPart = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        for (b, t) in [(minusBtn, -1), (plusBtn, 1)] { b.title = ""; b.isBordered = false; b.tag = t; b.target = self; b.action = #selector(step(_:)); addSubview(b) }
        SettingsDesign.addHoverTracking(to: self, move: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func setAccessibilityLabel(_ l: String?) {
        super.setAccessibilityLabel(l)
        minusBtn.setAccessibilityLabel(L("Decrease \(l ?? "")", "减少\(l ?? "")"))
        plusBtn.setAccessibilityLabel(L("Increase \(l ?? "")", "增加\(l ?? "")"))
    }
    override func layout() {
        super.layout()
        minusBtn.frame = NSRect(x: 0, y: 0, width: 22, height: bounds.height)
        plusBtn.frame = NSRect(x: bounds.width - 22, y: 0, width: 22, height: bounds.height)
        needsDisplay = true
    }
    private func updateButtons() { minusBtn.isEnabled = value > range.lowerBound; plusBtn.isEnabled = value < range.upperBound }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5), bw: CGFloat = 22
        let lr = CGRect(x: r.minX, y: r.minY, width: bw - 0.5, height: r.height), rr = CGRect(x: r.maxX - bw + 0.5, y: r.minY, width: bw - 0.5, height: r.height)
        ctx.setFillColor(p.cell.cgColor); ctx.fill(r)
        if hoveredPart == -1 && minusBtn.isEnabled { ctx.setFillColor(p.hover.cgColor); ctx.fill(lr) }
        else if hoveredPart == 1 && plusBtn.isEnabled { ctx.setFillColor(p.hover.cgColor); ctx.fill(rr) }
        SettingsDesign.strokeLines(ctx, [(CGPoint(x: r.minX + bw, y: r.minY), CGPoint(x: r.minX + bw, y: r.maxY)),
                                         (CGPoint(x: r.maxX - bw, y: r.minY), CGPoint(x: r.maxX - bw, y: r.maxY))], color: p.hairline)
        SettingsDesign.drawCentered("−", in: lr, font: SettingsDesign.mono(11, weight: .bold), color: minusBtn.isEnabled ? p.ink : p.dim.withAlphaComponent(0.35), dy: -0.5)
        SettingsDesign.drawCentered("+", in: rr, font: SettingsDesign.mono(11, weight: .bold), color: plusBtn.isEnabled ? p.ink : p.dim.withAlphaComponent(0.35), dy: -0.5)
        SettingsDesign.drawCentered("\(value)", in: r, font: SettingsDesign.mono(10.5, weight: .bold), color: p.ink)
        ctx.setStrokeColor(p.strong.withAlphaComponent(0.75).cgColor); ctx.setLineWidth(1); ctx.stroke(r)
    }

    override func mouseMoved(with e: NSEvent) {
        let x = convert(e.locationInWindow, from: nil).x
        let next = x < 22 ? -1 : (x > bounds.width - 22 ? 1 : 0)
        if next != hoveredPart { hoveredPart = next; needsDisplay = true }
    }
    override func mouseExited(with e: NSEvent) { if hoveredPart != 0 { hoveredPart = 0; needsDisplay = true } }
    @objc private func step(_ s: NSButton) {
        let next = min(range.upperBound, max(range.lowerBound, value + s.tag))
        guard next != value else { return }; value = next; onChange?(next)
    }
}

// MARK: - CAD Engineering Title Block

final class SettingsTitleBlockView: NSView {
    override var isFlipped: Bool { true }
    var appCount = 0 { didSet { needsDisplay = true } }
    var pageCount = 0 { didSet { needsDisplay = true } }
    var gridSpec = "7×5" { didSet { needsDisplay = true } }
    let refreshButton = SettingsPillButton(frame: .zero, title: "")
    let resetButton = SettingsPillButton(frame: .zero, title: "", isDestructive: true)

    override init(frame: NSRect) { super.init(frame: frame); addSubview(refreshButton); addSubview(resetButton) }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let tw = bounds.width - 28, rw = floor(tw * 0.56)
        refreshButton.frame = NSRect(x: 10, y: 81, width: rw, height: 26)
        resetButton.frame = NSRect(x: 18 + rw, y: 81, width: tw - rw, height: 26)
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = SettingsDesign.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(p.cell.cgColor); ctx.fill(bounds)
        let w = bounds.width, h = bounds.height, y1: CGFloat = 30.5, y2: CGFloat = 68.5, y3: CGFloat = 119.5
        let r1 = floor(w * 0.56) + 0.5, cw = floor(w / 3)
        let pS = floor(w * 0.36) + 0.5, szS = floor(w * 0.52) + 0.5, scS = floor(w * 0.75) + 0.5
        SettingsDesign.strokeLines(ctx, [
            (CGPoint(x: 0, y: y1), CGPoint(x: w, y: y1)), (CGPoint(x: 0, y: y2), CGPoint(x: w, y: y2)), (CGPoint(x: 0, y: y3), CGPoint(x: w, y: y3)),
            (CGPoint(x: r1, y: 0), CGPoint(x: r1, y: y1)), (CGPoint(x: cw + 0.5, y: y1), CGPoint(x: cw + 0.5, y: y2)), (CGPoint(x: cw * 2 + 0.5, y: y1), CGPoint(x: cw * 2 + 0.5, y: y2)),
            (CGPoint(x: pS, y: y3), CGPoint(x: pS, y: h)), (CGPoint(x: szS, y: y3), CGPoint(x: szS, y: h)), (CGPoint(x: scS, y: y3), CGPoint(x: scS, y: h))
        ], color: p.hairline, width: 0.9)

        SettingsDesign.drawCentered("LAUNCHER", in: CGRect(x: 0, y: 0, width: r1, height: y1), font: NSFont(name: "Georgia-Bold", size: 13) ?? SettingsDesign.mono(13, weight: .bold), color: p.ink, kern: 1.4)
        ("APPKIT" as NSString).draw(at: NSPoint(x: r1 + 10, y: 10), withAttributes: [.font: SettingsDesign.mono(8.5, weight: .medium), .foregroundColor: p.dim])
        let revAttrs: [NSAttributedString.Key: Any] = [.font: SettingsDesign.mono(10.5, weight: .bold), .foregroundColor: p.ink]
        let rev = "REV 1.0" as NSString
        rev.draw(at: NSPoint(x: w - rev.size(withAttributes: revAttrs).width - 10, y: 8.5), withAttributes: revAttrs)

        for (i, pair) in [(L("APPS", "应用数"), "\(appCount)"), (L("PAGES", "页面数"), "\(pageCount)"), (L("GRID", "网格"), gridSpec)].enumerated() {
            let x = CGFloat(i) * cw, cellW = i == 2 ? w - cw * 2 : cw
            (pair.0 as NSString).draw(at: NSPoint(x: x + 8, y: y1 + 4), withAttributes: [.font: SettingsDesign.mono(7.5, weight: .semibold), .foregroundColor: p.dim])
            SettingsDesign.drawCentered(pair.1, in: CGRect(x: x, y: y1 + 14, width: cellW, height: 22), font: SettingsDesign.mono(13, weight: .bold), color: p.ink)
        }
        (L("MAINTENANCE / ACTIONS", "维护与操作") as NSString).draw(at: NSPoint(x: 10, y: y2 + 3), withAttributes: [.font: SettingsDesign.mono(7.5, weight: .semibold), .foregroundColor: p.dim])

        // Third-Angle Projection symbol
        let sym = CGRect(x: 8, y: y3 + 4, width: pS - 16, height: h - y3 - 15)
        let cy = floor(sym.midY) + 0.5, cx = sym.minX + sym.width * 0.30, c1 = sym.minX + sym.width * 0.56, c2 = sym.minX + sym.width * 0.84
        ctx.saveGState(); ctx.setStrokeColor(p.dim.cgColor); ctx.setLineWidth(0.85)
        ctx.strokeEllipse(in: CGRect(x: cx - 6.5, y: cy - 6.5, width: 13, height: 13))
        ctx.strokeEllipse(in: CGRect(x: cx - 3.2, y: cy - 3.2, width: 6.4, height: 6.4))
        ctx.beginPath(); ctx.move(to: CGPoint(x: c1, y: cy - 3.2)); ctx.addLine(to: CGPoint(x: c2, y: cy - 6.5))
        ctx.addLine(to: CGPoint(x: c2, y: cy + 6.5)); ctx.addLine(to: CGPoint(x: c1, y: cy + 3.2)); ctx.closePath(); ctx.strokePath()
        ctx.setLineWidth(0.6); ctx.setLineDash(phase: 0, lengths: [4, 2, 1.5, 2])
        SettingsDesign.strokeLines(ctx, [(CGPoint(x: cx - 10.5, y: cy), CGPoint(x: c2 + 4, y: cy)), (CGPoint(x: cx, y: cy - 9.5), CGPoint(x: cx, y: cy + 9.5))], color: p.dim, width: 0.6)
        ctx.restoreGState()
        SettingsDesign.drawCentered("THIRD ANGLE PROJECTION", in: CGRect(x: 0, y: h - 12, width: pS, height: 10), font: SettingsDesign.mono(6.5, weight: .medium), color: p.dim)

        for (label, val, x, cw) in [("SIZE", "D", pS, szS - pS), ("SCALE", "1:1", szS, scS - szS), ("SHEET", "1 OF 1", scS, w - scS)] {
            (label as NSString).draw(at: NSPoint(x: x + 5, y: y3 + 3), withAttributes: [.font: SettingsDesign.mono(7, weight: .medium), .foregroundColor: p.dim])
            SettingsDesign.drawCentered(val, in: CGRect(x: x, y: y3 + 8, width: cw, height: h - y3 - 8), font: SettingsDesign.mono(10.5, weight: .bold), color: p.ink)
        }
    }
}
