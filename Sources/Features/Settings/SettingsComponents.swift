import AppKit
import QuartzCore

// MARK: - Classic iOS / Vintage Apple Skeuomorphic Theme

enum VintageTheme {
    struct Palette {
        let dark: Bool
        var stripeA: NSColor { dark ? NSColor(srgbRed: 0.118, green: 0.133, blue: 0.157, alpha: 1) : NSColor(srgbRed: 0.808, green: 0.831, blue: 0.859, alpha: 1) }
        var stripeB: NSColor { dark ? NSColor(srgbRed: 0.102, green: 0.116, blue: 0.137, alpha: 1) : NSColor(srgbRed: 0.776, green: 0.804, blue: 0.835, alpha: 1) }
        var cardBg: NSColor { dark ? NSColor(srgbRed: 0.157, green: 0.173, blue: 0.200, alpha: 1) : .white }
        var cardBorder: NSColor { dark ? NSColor(white: 1, alpha: 0.16) : NSColor(srgbRed: 0.659, green: 0.694, blue: 0.737, alpha: 1) }
        var cardEmboss: NSColor { dark ? NSColor(white: 0, alpha: 0.45) : NSColor(white: 1, alpha: 0.75) }
        var divider: NSColor { dark ? NSColor(white: 1, alpha: 0.10) : NSColor(srgbRed: 0.824, green: 0.843, blue: 0.867, alpha: 1) }
        var text: NSColor { dark ? NSColor(white: 0.95, alpha: 1) : NSColor(white: 0.08, alpha: 1) }
        var detail: NSColor { dark ? NSColor(srgbRed: 0.52, green: 0.73, blue: 0.99, alpha: 1) : NSColor(srgbRed: 0.220, green: 0.329, blue: 0.529, alpha: 1) }
        var muted: NSColor { dark ? NSColor(white: 0.65, alpha: 1) : NSColor(white: 0.48, alpha: 1) }
        var headerText: NSColor { dark ? NSColor(white: 0.78, alpha: 1) : NSColor(srgbRed: 0.298, green: 0.337, blue: 0.424, alpha: 1) }
        var headerShadow: NSColor { dark ? NSColor(white: 0, alpha: 0.6) : NSColor(white: 1, alpha: 0.82) }
        var chevron: NSColor { dark ? NSColor(white: 0.55, alpha: 1) : NSColor(white: 0.50, alpha: 1) }
    }

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func palette(for view: NSView) -> Palette {
        Palette(dark: isDark(view.effectiveAppearance))
    }

    static func fillGradient(_ ctx: CGContext, rect: CGRect, colors: [NSColor], locations: [CGFloat]? = nil) {
        guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: colors.map(\.cgColor) as CFArray, locations: locations) else { return }
        ctx.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: rect.minY),
                               end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
    }

    static func drawText(_ text: String, in rect: CGRect, font: NSFont, color: NSColor,
                         shadowColor: NSColor? = nil, shadowOffset: CGSize = CGSize(width: 0, height: -1),
                         align: NSTextAlignment = .center) {
        let p = NSMutableParagraphStyle(); p.alignment = align; p.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: p]
        if let sc = shadowColor {
            let s = NSShadow(); s.shadowColor = sc; s.shadowOffset = shadowOffset; s.shadowBlurRadius = 0
            attrs[.shadow] = s
        }
        let str = text as NSString
        let h = str.size(withAttributes: attrs).height
        str.draw(in: CGRect(x: rect.minX, y: floor(rect.midY - h / 2), width: rect.width, height: h + 1), withAttributes: attrs)
    }

    static func addHover(to view: NSView, move: Bool = false) {
        var opts: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect]
        if move { opts.insert(.mouseMoved) }
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: opts, owner: view, userInfo: nil))
    }
}

enum SettingsDesign {
    static func isDark(_ appearance: NSAppearance) -> Bool { VintageTheme.isDark(appearance) }
}

// MARK: - Classic Mac OS X Aqua Glossy Traffic-Light Buttons

final class VintageTrafficLightsView: NSView {
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    private enum OrbKind: Int, CaseIterable { case close = 0, minimize = 1, zoom = 2 }
    private var isHovered = false
    private var pressedIndex: Int?
    private var isWindowActive = true
    private var keyObservers: [NSObjectProtocol] = []

    private let orbSize: CGFloat = 14
    private let orbSpacing: CGFloat = 7

    override init(frame: NSRect) {
        super.init(frame: frame)
        VintageTheme.addHover(to: self, move: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { keyObservers.forEach { NotificationCenter.default.removeObserver($0) } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyObservers.forEach { NotificationCenter.default.removeObserver($0) }
        keyObservers.removeAll()
        guard let win = window else { return }
        isWindowActive = win.isKeyWindow || win.isMainWindow
        let nc = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification] {
            keyObservers.append(nc.addObserver(forName: name, object: win, queue: .main) { [weak self] _ in
                guard let self, let w = self.window else { return }
                let active = w.isKeyWindow || w.isMainWindow
                if active != self.isWindowActive { self.isWindowActive = active; self.needsDisplay = true }
            })
        }
        needsDisplay = true
    }

    private func rectForOrb(_ index: Int) -> CGRect {
        let y = floor((bounds.height - orbSize) / 2)
        return CGRect(x: CGFloat(index) * (orbSize + orbSpacing), y: y, width: orbSize, height: orbSize)
    }

    private func orbIndex(at point: NSPoint) -> Int? {
        for i in 0..<3 where rectForOrb(i).insetBy(dx: -2, dy: -2).contains(point) { return i }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let showColor = isWindowActive || isHovered
        for kind in OrbKind.allCases {
            let r = rectForOrb(kind.rawValue)
            let enabled = kind != .zoom
            let pressed = pressedIndex == kind.rawValue && enabled
            drawAquaOrb(ctx, in: r, kind: kind, colorful: showColor && enabled, pressed: pressed, showGlyph: isHovered && enabled)
        }
    }

    private func drawAquaOrb(_ ctx: CGContext, in rect: CGRect, kind: OrbKind, colorful: Bool, pressed: Bool, showGlyph: Bool) {
        let r = rect.insetBy(dx: 0.5, dy: 0.5)
        let circle = CGPath(ellipseIn: r, transform: nil)

        // Subtle recessed socket glow on the steel-blue bar
        ctx.saveGState()
        ctx.setFillColor(NSColor(white: 1, alpha: 0.36).cgColor)
        ctx.addPath(CGPath(ellipseIn: r.offsetBy(dx: 0, dy: 0.9), transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        // Classic Aqua gel gradient (deep top, saturated middle, bright caustic bottom)
        let colors: [NSColor]
        let strokeColor: NSColor
        if colorful {
            switch kind {
            case .close:
                colors = pressed
                    ? [NSColor(srgbRed: 0.52, green: 0.06, blue: 0.05, alpha: 1),
                       NSColor(srgbRed: 0.78, green: 0.14, blue: 0.11, alpha: 1),
                       NSColor(srgbRed: 0.92, green: 0.36, blue: 0.30, alpha: 1)]
                    : [NSColor(srgbRed: 0.68, green: 0.09, blue: 0.07, alpha: 1),
                       NSColor(srgbRed: 0.92, green: 0.22, blue: 0.18, alpha: 1),
                       NSColor(srgbRed: 1.00, green: 0.54, blue: 0.46, alpha: 1)]
                strokeColor = NSColor(srgbRed: 0.48, green: 0.08, blue: 0.06, alpha: 0.92)
            case .minimize:
                colors = pressed
                    ? [NSColor(srgbRed: 0.58, green: 0.35, blue: 0.03, alpha: 1),
                       NSColor(srgbRed: 0.80, green: 0.56, blue: 0.08, alpha: 1),
                       NSColor(srgbRed: 0.95, green: 0.78, blue: 0.30, alpha: 1)]
                    : [NSColor(srgbRed: 0.72, green: 0.44, blue: 0.04, alpha: 1),
                       NSColor(srgbRed: 0.95, green: 0.70, blue: 0.12, alpha: 1),
                       NSColor(srgbRed: 1.00, green: 0.92, blue: 0.48, alpha: 1)]
                strokeColor = NSColor(srgbRed: 0.56, green: 0.34, blue: 0.04, alpha: 0.92)
            case .zoom:
                colors = [NSColor(white: 0.56, alpha: 1), NSColor(white: 0.74, alpha: 1), NSColor(white: 0.88, alpha: 1)]
                strokeColor = NSColor(white: 0.36, alpha: 0.85)
            }
        } else {
            colors = [NSColor(srgbRed: 0.50, green: 0.55, blue: 0.62, alpha: 0.95),
                      NSColor(srgbRed: 0.68, green: 0.73, blue: 0.80, alpha: 0.95),
                      NSColor(srgbRed: 0.84, green: 0.88, blue: 0.93, alpha: 0.95)]
            strokeColor = NSColor(srgbRed: 0.30, green: 0.35, blue: 0.42, alpha: 0.85)
        }

        ctx.saveGState()
        ctx.addPath(circle); ctx.clip()
        VintageTheme.fillGradient(ctx, rect: r, colors: colors, locations: [0, 0.56, 1])

        // Bottom luminous internal caustic glow (signature Aqua marble feel)
        let causticRect = CGRect(x: r.minX + r.width * 0.16, y: r.minY + r.height * 0.54,
                                 width: r.width * 0.68, height: r.height * 0.42)
        ctx.saveGState()
        ctx.addPath(CGPath(ellipseIn: causticRect, transform: nil)); ctx.clip()
        VintageTheme.fillGradient(ctx, rect: causticRect,
                                  colors: [NSColor(white: 1, alpha: 0.0), NSColor(white: 1, alpha: colorful ? 0.55 : 0.38)])
        ctx.restoreGState()

        // Top glossy white glass specular highlight
        let glossRect = CGRect(x: r.minX + r.width * 0.18, y: r.minY + 0.8,
                               width: r.width * 0.64, height: r.height * 0.44)
        ctx.saveGState()
        ctx.addPath(CGPath(ellipseIn: glossRect, transform: nil)); ctx.clip()
        VintageTheme.fillGradient(ctx, rect: glossRect,
                                  colors: [NSColor(white: 1, alpha: 0.92), NSColor(white: 1, alpha: 0.16)])
        ctx.restoreGState()

        // Inner top shadow rim for depth
        ctx.addPath(circle)
        ctx.setStrokeColor(NSColor(white: 0, alpha: 0.20).cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()

        // Crisp outer border
        ctx.addPath(circle)
        ctx.setStrokeColor(strokeColor.cgColor)
        ctx.setLineWidth(0.85)
        ctx.strokePath()

        // Classic engraved hover glyph (× / −)
        if showGlyph {
            let cx = r.midX, cy = r.midY
            let glyphColor = kind == .close
                ? NSColor(srgbRed: 0.32, green: 0.02, blue: 0.01, alpha: 0.88)
                : NSColor(srgbRed: 0.40, green: 0.22, blue: 0.01, alpha: 0.88)
            for (dy, col) in [(0.6 as CGFloat, NSColor(white: 1, alpha: 0.45)), (0.0 as CGFloat, glyphColor)] {
                ctx.saveGState()
                ctx.setStrokeColor(col.cgColor); ctx.setLineWidth(1.55); ctx.setLineCap(.round)
                if kind == .close {
                    ctx.move(to: CGPoint(x: cx - 2.6, y: cy - 2.6 + dy)); ctx.addLine(to: CGPoint(x: cx + 2.6, y: cy + 2.6 + dy))
                    ctx.move(to: CGPoint(x: cx + 2.6, y: cy - 2.6 + dy)); ctx.addLine(to: CGPoint(x: cx - 2.6, y: cy + 2.6 + dy))
                } else if kind == .minimize {
                    ctx.move(to: CGPoint(x: cx - 3.0, y: cy + dy)); ctx.addLine(to: CGPoint(x: cx + 3.0, y: cy + dy))
                }
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    override func mouseEntered(with e: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with e: NSEvent) { isHovered = false; pressedIndex = nil; needsDisplay = true }

    override func mouseDown(with e: NSEvent) {
        let pt = convert(e.locationInWindow, from: nil)
        guard let idx = orbIndex(at: pt), idx != OrbKind.zoom.rawValue else { return }
        pressedIndex = idx; needsDisplay = true
    }

    override func mouseDragged(with e: NSEvent) {
        guard pressedIndex != nil else { return }
        let pt = convert(e.locationInWindow, from: nil)
        let inside = orbIndex(at: pt) == pressedIndex
        if !inside { pressedIndex = nil; needsDisplay = true }
    }

    override func mouseUp(with e: NSEvent) {
        guard let idx = pressedIndex else { return }
        pressedIndex = nil; needsDisplay = true
        let pt = convert(e.locationInWindow, from: nil)
        guard orbIndex(at: pt) == idx else { return }
        if idx == OrbKind.close.rawValue { window?.performClose(nil) }
        else if idx == OrbKind.minimize.rawValue { window?.performMiniaturize(nil) }
    }
}

// MARK: - Glossy Steel-Blue Navigation Bar

final class VintageNavBar: NSView {
    override var isFlipped: Bool { true }
    var titleText = "" { didSet { needsDisplay = true } }
    private let trafficLights = VintageTrafficLightsView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(trafficLights)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let tlWidth: CGFloat = 56, tlHeight: CGFloat = 20
        trafficLights.frame = NSRect(x: 14, y: floor((bounds.height - tlHeight) / 2), width: tlWidth, height: tlHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let dark = VintageTheme.palette(for: self).dark
        let w = bounds.width, h = bounds.height, mid = floor(h * 0.50)

        let topCols = dark
            ? [NSColor(srgbRed: 0.27, green: 0.32, blue: 0.39, alpha: 1), NSColor(srgbRed: 0.20, green: 0.24, blue: 0.30, alpha: 1)]
            : [NSColor(srgbRed: 0.698, green: 0.757, blue: 0.824, alpha: 1), NSColor(srgbRed: 0.545, green: 0.624, blue: 0.718, alpha: 1)]
        let botCols = dark
            ? [NSColor(srgbRed: 0.16, green: 0.20, blue: 0.26, alpha: 1), NSColor(srgbRed: 0.13, green: 0.16, blue: 0.21, alpha: 1)]
            : [NSColor(srgbRed: 0.451, green: 0.541, blue: 0.647, alpha: 1), NSColor(srgbRed: 0.380, green: 0.471, blue: 0.584, alpha: 1)]

        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: mid))
        VintageTheme.fillGradient(ctx, rect: CGRect(x: 0, y: 0, width: w, height: mid), colors: topCols)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: mid, width: w, height: h - mid))
        VintageTheme.fillGradient(ctx, rect: CGRect(x: 0, y: mid, width: w, height: h - mid), colors: botCols)
        ctx.restoreGState()

        ctx.setFillColor(NSColor(white: 1, alpha: dark ? 0.14 : 0.46).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 1))
        ctx.setFillColor(NSColor(srgbRed: 0.16, green: 0.21, blue: 0.28, alpha: 0.88).cgColor)
        ctx.fill(CGRect(x: 0, y: h - 1, width: w, height: 1))

        VintageTheme.drawText(titleText, in: CGRect(x: 90, y: 1, width: w - 180, height: h - 2),
                              font: NSFont.boldSystemFont(ofSize: 16), color: .white,
                              shadowColor: NSColor(white: 0, alpha: 0.52), shadowOffset: CGSize(width: 0, height: 1))
    }
}

// MARK: - Classic Vertical Pinstripe Canvas & Section Header

final class VintagePinstripeCanvas: NSView {
    override var isFlipped: Bool { true }
    var onLayout: (() -> Void)?
    var footerText = "" { didSet { needsDisplay = true } }
    var footerRect = NSRect.zero { didSet { needsDisplay = true } }

    override func layout() { super.layout(); onLayout?(); needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let p = VintageTheme.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        p.stripeA.setFill(); dirtyRect.fill()

        ctx.setFillColor(p.stripeB.cgColor)
        let startX = floor(dirtyRect.minX / 7) * 7
        for x in stride(from: startX, to: dirtyRect.maxX, by: 7) {
            ctx.fill(CGRect(x: x, y: dirtyRect.minY, width: 2.5, height: dirtyRect.height))
        }
        let sh = CGRect(x: 0, y: 44, width: bounds.width, height: 4)
        if dirtyRect.intersects(sh) {
            ctx.saveGState(); ctx.clip(to: sh)
            VintageTheme.fillGradient(ctx, rect: sh, colors: [NSColor(white: 0, alpha: 0.16), NSColor(white: 0, alpha: 0)])
            ctx.restoreGState()
        }
        if !footerText.isEmpty && footerRect.width > 0 {
            VintageTheme.drawText(footerText, in: footerRect, font: .systemFont(ofSize: 11, weight: .medium),
                                  color: p.headerText, shadowColor: p.headerShadow, shadowOffset: CGSize(width: 0, height: -1))
        }
    }
}

final class VintageSectionHeader: NSView {
    override var isFlipped: Bool { true }
    var text: String { didSet { needsDisplay = true } }
    init(frame: NSRect, text: String) { self.text = text; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let p = VintageTheme.palette(for: self)
        VintageTheme.drawText(text, in: CGRect(x: 8, y: 0, width: bounds.width - 16, height: bounds.height),
                              font: .boldSystemFont(ofSize: 12), color: p.headerText,
                              shadowColor: p.headerShadow, shadowOffset: CGSize(width: 0, height: -1), align: .left)
    }
}

// MARK: - Grouped Rounded White Card

final class VintageGroupCard: NSView {
    override var isFlipped: Bool { true }
    var dividerYs: [CGFloat] = [] { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let p = VintageTheme.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1, height: bounds.height - 2)
        let path = CGPath(roundedRect: r, cornerWidth: 10, cornerHeight: 10, transform: nil)
        let embossPath = CGPath(roundedRect: r.offsetBy(dx: 0, dy: 1), cornerWidth: 10, cornerHeight: 10, transform: nil)

        ctx.saveGState()
        ctx.addPath(embossPath); ctx.setStrokeColor(p.cardEmboss.cgColor); ctx.setLineWidth(1); ctx.strokePath()
        ctx.addPath(path); ctx.setFillColor(p.cardBg.cgColor); ctx.fillPath()
        ctx.addPath(path); ctx.clip()

        ctx.setFillColor(p.divider.cgColor)
        for y in dividerYs { ctx.fill(CGRect(x: 0, y: floor(y), width: bounds.width, height: 1)) }
        ctx.restoreGState()

        ctx.addPath(path); ctx.setStrokeColor(p.cardBorder.cgColor); ctx.setLineWidth(1); ctx.strokePath()
    }
}

// MARK: - Classic Glossy 26x26 Row Icon Badge

final class VintageIconBadge: NSView {
    override var isFlipped: Bool { true }
    private let symbolName: String
    private let topColor: NSColor, bottomColor: NSColor

    init(frame: NSRect, symbol: String, top: NSColor, bottom: NSColor) {
        symbolName = symbol; topColor = top; bottomColor = bottom
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = CGPath(roundedRect: r, cornerWidth: 6, cornerHeight: 6, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -0.8), blur: 1.5, color: NSColor(white: 0, alpha: 0.25).cgColor)
        ctx.addPath(path); ctx.setFillColor(bottomColor.cgColor); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        VintageTheme.fillGradient(ctx, rect: r, colors: [topColor, bottomColor])

        let gloss = CGMutablePath()
        gloss.move(to: CGPoint(x: r.minX, y: r.minY))
        gloss.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        gloss.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.46))
        gloss.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.46),
                           control: CGPoint(x: r.midX, y: r.minY + r.height * 0.60))
        gloss.closeSubpath()
        ctx.addPath(gloss); ctx.clip()
        VintageTheme.fillGradient(ctx, rect: CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height * 0.58),
                                  colors: [NSColor(white: 1, alpha: 0.56), NSColor(white: 1, alpha: 0.14)])
        ctx.restoreGState()

        ctx.addPath(path); ctx.setStrokeColor(NSColor(white: 0, alpha: 0.22).cgColor); ctx.setLineWidth(0.8); ctx.strokePath()

        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .bold)) {
            let tinted = NSImage(size: img.size, flipped: false) { rect in
                img.draw(in: rect)
                NSColor.white.set(); rect.fill(using: .sourceAtop); return true
            }
            let sz = img.size
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -0.8), blur: 1, color: NSColor(white: 0, alpha: 0.45).cgColor)
            tinted.draw(in: CGRect(x: floor(bounds.midX - sz.width / 2), y: floor(bounds.midY - sz.height / 2), width: sz.width, height: sz.height))
            ctx.restoreGState()
        }
    }
}

// MARK: - Authentic iOS 1–5 Rectangular ON/OFF Skeuomorphic Switch

final class VintageSwitch: NSButton {
    override var isFlipped: Bool { true }
    var onToggle: ((Bool) -> Void)?
    var isOn = false { didSet { guard isOn != oldValue else { return }; setAccessibilityValue(isOn ? 1 : 0); needsDisplay = true } }
    override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.45; needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame); title = ""; isBordered = false; target = self; action = #selector(clicked)
        setAccessibilityRole(.checkBox); setAccessibilityValue(0)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let trackPath = CGPath(roundedRect: r, cornerWidth: 5, cornerHeight: 5, transform: nil)

        ctx.saveGState()
        ctx.addPath(trackPath); ctx.clip()
        if isOn {
            VintageTheme.fillGradient(ctx, rect: r, colors: [
                NSColor(srgbRed: 0.145, green: 0.412, blue: 0.784, alpha: 1),
                NSColor(srgbRed: 0.290, green: 0.580, blue: 0.929, alpha: 1),
                NSColor(srgbRed: 0.400, green: 0.678, blue: 0.969, alpha: 1)
            ], locations: [0, 0.55, 1])
        } else {
            VintageTheme.fillGradient(ctx, rect: r, colors: [
                NSColor(white: 0.80, alpha: 1), NSColor(white: 0.92, alpha: 1), NSColor(white: 0.97, alpha: 1)
            ], locations: [0, 0.45, 1])
        }
        VintageTheme.fillGradient(ctx, rect: CGRect(x: r.minX, y: r.minY, width: r.width, height: 4),
                                  colors: [NSColor(white: 0, alpha: 0.22), NSColor(white: 0, alpha: 0)])

        let knobW = floor(r.width * 0.44)
        let labelRect = isOn ? CGRect(x: r.minX + 2, y: r.minY, width: r.width - knobW - 2, height: r.height)
                             : CGRect(x: r.minX + knobW, y: r.minY, width: r.width - knobW - 2, height: r.height)
        VintageTheme.drawText(isOn ? "ON" : "OFF", in: labelRect, font: .boldSystemFont(ofSize: 12),
                              color: isOn ? .white : NSColor(white: 0.47, alpha: 1),
                              shadowColor: isOn ? NSColor(white: 0, alpha: 0.40) : NSColor(white: 1, alpha: 0.8),
                              shadowOffset: CGSize(width: 0, height: isOn ? 1 : -1))

        let knobX = isOn ? r.maxX - knobW : r.minX
        let knob = CGRect(x: knobX, y: r.minY, width: knobW, height: r.height)
        let knobPath = CGPath(roundedRect: knob, cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: isOn ? -1 : 1, height: 0), blur: 2, color: NSColor(white: 0, alpha: 0.28).cgColor)
        ctx.addPath(knobPath); ctx.setFillColor(NSColor.white.cgColor); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState(); ctx.addPath(knobPath); ctx.clip()
        VintageTheme.fillGradient(ctx, rect: knob, colors: [NSColor(white: 0.86, alpha: 1), NSColor(white: 0.98, alpha: 1)])
        ctx.restoreGState()

        ctx.addPath(knobPath); ctx.setStrokeColor(NSColor(white: 0.56, alpha: 1).cgColor); ctx.setLineWidth(0.9); ctx.strokePath()
        ctx.restoreGState()

        ctx.addPath(trackPath); ctx.setStrokeColor(NSColor(white: 0, alpha: isOn ? 0.34 : 0.30).cgColor); ctx.setLineWidth(1); ctx.strokePath()
    }

    @objc private func clicked() { guard isEnabled else { return }; isOn.toggle(); onToggle?(isOn) }
}

// MARK: - Classic Value PopUp Row Control (Muted Blue Value + Chevron ›)

final class VintageValuePopUp: NSView {
    override var isFlipped: Bool { true }
    var options: [String] = [] { didSet { popup.removeAllItems(); popup.addItems(withTitles: options); syncTitle() } }
    var selectedIndex: Int { get { popup.indexOfSelectedItem } set { popup.selectItem(at: newValue); syncTitle() } }
    var onSelectIndex: ((Int) -> Void)?
    private var displayedText = ""
    private let popup = NSPopUpButton(frame: .zero, pullsDown: false)

    init() {
        super.init(frame: .zero)
        popup.isBordered = false; popup.alphaValue = 0.001; popup.target = self; popup.action = #selector(pick)
        addSubview(popup)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func setAccessibilityLabel(_ l: String?) { super.setAccessibilityLabel(l); popup.setAccessibilityLabel(l) }
    override func layout() { super.layout(); popup.frame = bounds }

    override func draw(_ dirtyRect: NSRect) {
        let p = VintageTheme.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        VintageTheme.drawText(displayedText, in: CGRect(x: 0, y: 0, width: bounds.width - 14, height: bounds.height),
                              font: .systemFont(ofSize: 13, weight: .regular), color: p.detail, align: .right)
        let cx = bounds.width - 6, cy = bounds.midY
        ctx.setStrokeColor(p.chevron.cgColor); ctx.setLineWidth(2.1); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: cx - 3.5, y: cy - 4.5)); ctx.addLine(to: CGPoint(x: cx + 1, y: cy))
        ctx.addLine(to: CGPoint(x: cx - 3.5, y: cy + 4.5)); ctx.strokePath()
    }

    private func syncTitle() { displayedText = popup.titleOfSelectedItem ?? ""; needsDisplay = true }
    @objc private func pick() { syncTitle(); onSelectIndex?(selectedIndex) }
}

// MARK: - Classic Glossy Segmented Control

final class VintageSegmentedControl: NSView {
    override var isFlipped: Bool { true }
    var options: [String] = [] { didSet { rebuild() } }
    var selectedIndex = 0 { didSet { needsDisplay = true } }
    var onSelectIndex: ((Int) -> Void)?
    private var buttons: [NSButton] = []

    private func rebuild() {
        buttons.forEach { $0.removeFromSuperview() }; buttons.removeAll()
        for (i, t) in options.enumerated() {
            let b = NSButton(title: "", target: self, action: #selector(clicked(_:)))
            b.tag = i; b.isBordered = false; b.setAccessibilityRole(.radioButton); b.setAccessibilityLabel(t)
            addSubview(b); buttons.append(b)
        }
        needsLayout = true; needsDisplay = true
    }

    override func layout() {
        super.layout(); guard !buttons.isEmpty else { return }
        let sw = bounds.width / CGFloat(buttons.count)
        for (i, b) in buttons.enumerated() { b.frame = NSRect(x: floor(CGFloat(i) * sw), y: 0, width: ceil(sw), height: bounds.height) }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, !options.isEmpty else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = CGPath(roundedRect: r, cornerWidth: 6, cornerHeight: 6, transform: nil)
        let sel = max(0, min(selectedIndex, options.count - 1))

        ctx.saveGState(); ctx.addPath(path); ctx.clip()
        VintageTheme.fillGradient(ctx, rect: r, colors: [NSColor(white: 0.99, alpha: 1), NSColor(white: 0.85, alpha: 1)])
        let sw = r.width / CGFloat(options.count)
        let selR = CGRect(x: r.minX + CGFloat(sel) * sw, y: r.minY, width: sw, height: r.height)
        ctx.saveGState(); ctx.clip(to: selR)
        VintageTheme.fillGradient(ctx, rect: selR, colors: [
            NSColor(srgbRed: 0.18, green: 0.46, blue: 0.84, alpha: 1),
            NSColor(srgbRed: 0.34, green: 0.62, blue: 0.94, alpha: 1)
        ])
        ctx.restoreGState()

        ctx.setFillColor(NSColor(white: 0.58, alpha: 0.7).cgColor)
        for i in 1..<options.count { ctx.fill(CGRect(x: floor(r.minX + CGFloat(i) * sw), y: r.minY, width: 1, height: r.height)) }
        for (i, title) in options.enumerated() {
            let segR = CGRect(x: r.minX + CGFloat(i) * sw, y: r.minY, width: sw, height: r.height)
            let isSel = i == sel
            VintageTheme.drawText(title, in: segR, font: .systemFont(ofSize: 11.5, weight: isSel ? .bold : .semibold),
                                  color: isSel ? .white : NSColor(white: 0.25, alpha: 1),
                                  shadowColor: isSel ? NSColor(white: 0, alpha: 0.42) : NSColor(white: 1, alpha: 0.8),
                                  shadowOffset: CGSize(width: 0, height: isSel ? 1 : -1))
        }
        ctx.restoreGState()
        ctx.addPath(path); ctx.setStrokeColor(NSColor(white: 0.55, alpha: 0.9).cgColor); ctx.setLineWidth(1); ctx.strokePath()
    }

    @objc private func clicked(_ s: NSButton) {
        guard s.tag != selectedIndex else { return }; selectedIndex = s.tag; onSelectIndex?(s.tag)
    }
}

// MARK: - Classic Glossy Stepper

final class VintageStepper: NSView {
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
    private var hovered = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        for (b, t) in [(minusBtn, -1), (plusBtn, 1)] { b.title = ""; b.isBordered = false; b.tag = t; b.target = self; b.action = #selector(step(_:)); addSubview(b) }
        VintageTheme.addHover(to: self, move: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func setAccessibilityLabel(_ l: String?) {
        super.setAccessibilityLabel(l)
        minusBtn.setAccessibilityLabel(L("Decrease \(l ?? "")", "减少\(l ?? "")"))
        plusBtn.setAccessibilityLabel(L("Increase \(l ?? "")", "增加\(l ?? "")"))
    }
    override func layout() {
        super.layout()
        minusBtn.frame = NSRect(x: 0, y: 0, width: 26, height: bounds.height)
        plusBtn.frame = NSRect(x: bounds.width - 26, y: 0, width: 26, height: bounds.height)
        needsDisplay = true
    }
    private func updateButtons() { minusBtn.isEnabled = value > range.lowerBound; plusBtn.isEnabled = value < range.upperBound }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5), bw: CGFloat = 26
        let path = CGPath(roundedRect: r, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.saveGState(); ctx.addPath(path); ctx.clip()
        VintageTheme.fillGradient(ctx, rect: r, colors: [NSColor(white: 0.99, alpha: 1), NSColor(white: 0.85, alpha: 1)])
        let midR = CGRect(x: r.minX + bw, y: r.minY, width: r.width - bw * 2, height: r.height)
        ctx.setFillColor(NSColor(white: 0.95, alpha: 1).cgColor); ctx.fill(midR)
        if hovered == -1 && minusBtn.isEnabled { ctx.setFillColor(NSColor(white: 0, alpha: 0.08).cgColor); ctx.fill(CGRect(x: r.minX, y: r.minY, width: bw, height: r.height)) }
        if hovered == 1 && plusBtn.isEnabled { ctx.setFillColor(NSColor(white: 0, alpha: 0.08).cgColor); ctx.fill(CGRect(x: r.maxX - bw, y: r.minY, width: bw, height: r.height)) }
        ctx.setFillColor(NSColor(white: 0.62, alpha: 0.8).cgColor)
        ctx.fill(CGRect(x: r.minX + bw, y: r.minY, width: 1, height: r.height))
        ctx.fill(CGRect(x: r.maxX - bw, y: r.minY, width: 1, height: r.height))

        VintageTheme.drawText("−", in: CGRect(x: r.minX, y: r.minY - 0.5, width: bw, height: r.height), font: .boldSystemFont(ofSize: 13), color: NSColor(white: minusBtn.isEnabled ? 0.22 : 0.65, alpha: 1))
        VintageTheme.drawText("+", in: CGRect(x: r.maxX - bw, y: r.minY - 0.5, width: bw, height: r.height), font: .boldSystemFont(ofSize: 13), color: NSColor(white: plusBtn.isEnabled ? 0.22 : 0.65, alpha: 1))
        VintageTheme.drawText("\(value)", in: midR, font: .boldSystemFont(ofSize: 12), color: NSColor(srgbRed: 0.22, green: 0.33, blue: 0.53, alpha: 1))
        ctx.restoreGState()
        ctx.addPath(path); ctx.setStrokeColor(NSColor(white: 0.56, alpha: 0.9).cgColor); ctx.setLineWidth(1); ctx.strokePath()
    }

    override func mouseMoved(with e: NSEvent) {
        let x = convert(e.locationInWindow, from: nil).x
        let n = x < 26 ? -1 : (x > bounds.width - 26 ? 1 : 0)
        if n != hovered { hovered = n; needsDisplay = true }
    }
    override func mouseExited(with e: NSEvent) { if hovered != 0 { hovered = 0; needsDisplay = true } }
    @objc private func step(_ s: NSButton) {
        let n = min(range.upperBound, max(range.lowerBound, value + s.tag))
        guard n != value else { return }; value = n; onChange?(n)
    }
}

// MARK: - Classic Glossy iOS Button (Silver / Blue / Destructive Red)

final class VintageGlossyButton: NSButton {
    enum Style { case silver, blue, red }
    override var isFlipped: Bool { true }
    var onClick: (() -> Void)?
    private let buttonStyle: Style
    private var isHovered = false
    override var title: String { didSet { needsDisplay = true } }
    override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.45; needsDisplay = true } }

    init(frame: NSRect, title: String, style: Style = .silver) {
        buttonStyle = style; super.init(frame: frame)
        self.title = title; isBordered = false; target = self; action = #selector(clicked)
        VintageTheme.addHover(to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5), mid = floor(r.height * 0.5)
        let path = CGPath(roundedRect: r, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.saveGState(); ctx.addPath(path); ctx.clip()

        let (top, bot, textCol, borderCol, shCol): ([NSColor], [NSColor], NSColor, NSColor, NSColor)
        switch buttonStyle {
        case .silver:
            top = [NSColor(white: isHovered ? 0.96 : 1.0, alpha: 1), NSColor(white: isHovered ? 0.88 : 0.93, alpha: 1)]
            bot = [NSColor(white: isHovered ? 0.83 : 0.88, alpha: 1), NSColor(white: isHovered ? 0.87 : 0.91, alpha: 1)]
            textCol = NSColor(white: 0.16, alpha: 1); borderCol = NSColor(white: 0.56, alpha: 0.95); shCol = NSColor(white: 1, alpha: 0.85)
        case .blue:
            top = [NSColor(srgbRed: 0.45, green: 0.67, blue: 0.94, alpha: 1), NSColor(srgbRed: 0.27, green: 0.52, blue: 0.86, alpha: 1)]
            bot = [NSColor(srgbRed: 0.19, green: 0.45, blue: 0.81, alpha: 1), NSColor(srgbRed: 0.25, green: 0.53, blue: 0.88, alpha: 1)]
            textCol = .white; borderCol = NSColor(srgbRed: 0.14, green: 0.34, blue: 0.65, alpha: 1); shCol = NSColor(white: 0, alpha: 0.42)
        case .red:
            top = [NSColor(srgbRed: 0.93, green: 0.45, blue: 0.43, alpha: 1), NSColor(srgbRed: 0.85, green: 0.25, blue: 0.22, alpha: 1)]
            bot = [NSColor(srgbRed: 0.78, green: 0.14, blue: 0.12, alpha: 1), NSColor(srgbRed: 0.82, green: 0.20, blue: 0.18, alpha: 1)]
            textCol = .white; borderCol = NSColor(srgbRed: 0.56, green: 0.10, blue: 0.08, alpha: 1); shCol = NSColor(white: 0, alpha: 0.45)
        }
        ctx.saveGState(); ctx.clip(to: CGRect(x: r.minX, y: r.minY, width: r.width, height: mid))
        VintageTheme.fillGradient(ctx, rect: CGRect(x: r.minX, y: r.minY, width: r.width, height: mid), colors: top); ctx.restoreGState()
        ctx.saveGState(); ctx.clip(to: CGRect(x: r.minX, y: r.minY + mid, width: r.width, height: r.height - mid))
        VintageTheme.fillGradient(ctx, rect: CGRect(x: r.minX, y: r.minY + mid, width: r.width, height: r.height - mid), colors: bot); ctx.restoreGState()
        ctx.restoreGState()

        ctx.addPath(path); ctx.setStrokeColor(borderCol.cgColor); ctx.setLineWidth(1); ctx.strokePath()
        VintageTheme.drawText(title, in: r, font: .systemFont(ofSize: 11.5, weight: .semibold), color: textCol,
                              shadowColor: shCol, shadowOffset: CGSize(width: 0, height: buttonStyle == .silver ? -1 : 1))
    }

    override func mouseEntered(with e: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with e: NSEvent) { isHovered = false; needsDisplay = true }
    @objc private func clicked() { onClick?() }
}

// MARK: - Classic Specimen Card (Icon Style & Dock Icon Picker)

final class VintageSpecimenCard: NSButton {
    override var isFlipped: Bool { true }
    var onClick: (() -> Void)?
    private let iconView = NSImageView()
    private let captionText: String, iconSide: CGFloat
    private var isSelectedChoice = false, isHovered = false

    init(title: String, iconSide: CGFloat) {
        captionText = title; self.iconSide = iconSide; super.init(frame: .zero)
        self.title = ""; isBordered = false; target = self; action = #selector(clicked)
        setAccessibilityRole(.radioButton); setAccessibilityLabel(title); setAccessibilityValue(0); toolTip = title
        iconView.imageScaling = .scaleProportionallyUpOrDown; addSubview(iconView)
        VintageTheme.addHover(to: self)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        iconView.frame = NSRect(x: floor((bounds.width - iconSide) / 2), y: 6, width: iconSide, height: iconSide)
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = VintageTheme.palette(for: self)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = CGPath(roundedRect: r, cornerWidth: 7, cornerHeight: 7, transform: nil)
        ctx.saveGState(); ctx.addPath(path); ctx.clip()
        if isSelectedChoice {
            VintageTheme.fillGradient(ctx, rect: r, colors: [
                NSColor(srgbRed: 0.25, green: 0.54, blue: 0.90, alpha: p.dark ? 0.35 : 0.16),
                NSColor(srgbRed: 0.18, green: 0.44, blue: 0.80, alpha: p.dark ? 0.22 : 0.08)
            ])
        } else {
            ctx.setFillColor((isHovered ? NSColor(white: p.dark ? 1 : 0, alpha: 0.05) : NSColor.clear).cgColor); ctx.fill(r)
        }
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setStrokeColor((isSelectedChoice ? NSColor(srgbRed: 0.22, green: 0.49, blue: 0.86, alpha: 1) : p.divider).cgColor)
        ctx.setLineWidth(isSelectedChoice ? 1.6 : 1); ctx.strokePath()

        VintageTheme.drawText(captionText, in: CGRect(x: 2, y: bounds.height - 17, width: bounds.width - 4, height: 15),
                              font: .systemFont(ofSize: 10.5, weight: isSelectedChoice ? .bold : .medium),
                              color: isSelectedChoice ? p.detail : p.muted)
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
