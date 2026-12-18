import AppKit
import UniformTypeIdentifiers

/// Runtime system-icon lookup and vector artwork for Launcher’s Dock icons.
enum DockIconArtwork {
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let top = CGPoint(x: 50, y: 9), bottom = CGPoint(x: 50, y: 91)

    private static let systemGridURL: URL? = [
        ("/System/Applications/Apps.app", "com.apple.apps.launcher"),
        ("/System/Applications/Launchpad.app", "com.apple.launchpad")
    ].lazy.compactMap { p, id in Bundle(path: p)?.bundleIdentifier == id ? URL(fileURLWithPath: p) : nil }.first

    private static let systemGridAvailability: (light: Bool, dark: Bool) = {
        guard let light = systemGridRaster(.aqua, 128),
              let generic = workspaceRaster(.aqua, 128, { NSWorkspace.shared.icon(for: .applicationBundle) }),
              light.dataProvider?.data != generic.dataProvider?.data else { return (false, false) }
        guard let dark = systemGridRaster(.darkAqua, 128),
              dark.dataProvider?.data != generic.dataProvider?.data else { return (true, false) }
        return (true, meanLuminance(dark) < meanLuminance(light) - 0.12)
    }()

    static func renderSystemGrid(darkVariant: Bool, pixels: Int) -> CGImage? {
        guard darkVariant ? systemGridAvailability.dark : systemGridAvailability.light else { return nil }
        return systemGridRaster(darkVariant ? .darkAqua : .aqua, pixels)
    }

    private static func systemGridRaster(_ app: NSAppearance.Name, _ px: Int) -> CGImage? {
        systemGridURL.flatMap { url in workspaceRaster(app, px) { NSWorkspace.shared.icon(forFile: url.path) } }
    }

    private static func workspaceRaster(_ name: NSAppearance.Name, _ px: Int, _ icon: () -> NSImage) -> CGImage? {
        guard let app = NSAppearance(named: name), let ctx = bitmap(px) else { return nil }
        app.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ctx.interpolationQuality = .high
            icon().draw(in: CGRect(x: 0, y: 0, width: px, height: px))
        }
        return ctx.makeImage()
    }

    private static func meanLuminance(_ image: CGImage) -> Double {
        let rep = NSBitmapImageRep(cgImage: image)
        var lum = 0.0, op = 0.0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                lum += (0.213 * c.redComponent + 0.715 * c.greenComponent + 0.072 * c.blueComponent) * c.alphaComponent
                op += c.alphaComponent
            }
        }
        return lum / max(op, 1)
    }

    private static func bitmap(_ px: Int) -> CGContext? {
        CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func render(style: DockIconStyle, darkVariant: Bool, pixels: Int) -> CGImage? {
        guard let ctx = bitmap(pixels) else { return nil }
        let s = CGFloat(pixels) / 100
        ctx.translateBy(x: 0, y: CGFloat(pixels)); ctx.scaleBy(x: s, y: -s)
        let metal = style == .rocket, dark = darkVariant && !metal
        let frame = enclosure(), face = enclosure(inset: metal ? 2.8 : 1.25)
        let rim: [UInt32] = metal ? [0xF3FDFF, 0xCDE3E7, 0xA6ADB0, 0x92989A] : (dark ? [0x777773, 0x50504D, 0x575753] : [0xFFFFFF, 0xF5F7FA, 0xFFFFFF])
        let mat: [UInt32] = metal ? [0xCBDDE3, 0xB3C5C9, 0x929E9F, 0x737A7D] : (dark ? [0x373736, 0x282827, 0x141415] : [0xFFFFFF, 0xF8F9FB, 0xE9EAED])
        dropShadow(ctx, frame, 1.5, 2.4, s, 0x10131C, dark ? 0.39 : 0.24)
        paint(ctx, frame, rim.map { color($0) }, top, bottom)
        paint(ctx, face, mat.map { color($0) }, top, bottom)
        if metal {
            glow(ctx, face, CGPoint(x: 23, y: 11), 59, 0xF0FCFF, 0.25)
            glow(ctx, face, CGPoint(x: 85, y: 88), 58, 0x292F31, 0.16)
        }
        bevel(ctx, face, metal ? 1.05 : 0.7, [color(0xFFFFFF, metal ? 0.68 : 0.24), color(0xFFFFFF, 0), color(0x20272D, metal ? 0.36 : 0.12)], top, bottom)
        switch style {
        case .rocket: drawRocket(ctx, s)
        case .grid: drawGrid(ctx, darkVariant, s)
        case .layers: drawLayers(ctx, darkVariant, s)
        }
        return ctx.makeImage()
    }

    private static func enclosure(inset: CGFloat = 0) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 35, y: 9)); p.addLine(to: CGPoint(x: 65, y: 9))
        p.addCurve(to: CGPoint(x: 85, y: 15), control1: CGPoint(x: 77, y: 9), control2: CGPoint(x: 81, y: 11))
        p.addCurve(to: CGPoint(x: 91, y: 35), control1: CGPoint(x: 89, y: 19), control2: CGPoint(x: 91, y: 23))
        p.addLine(to: CGPoint(x: 91, y: 65))
        p.addCurve(to: CGPoint(x: 85, y: 85), control1: CGPoint(x: 91, y: 77), control2: CGPoint(x: 89, y: 81))
        p.addCurve(to: CGPoint(x: 65, y: 91), control1: CGPoint(x: 81, y: 89), control2: CGPoint(x: 77, y: 91))
        p.addLine(to: CGPoint(x: 35, y: 91))
        p.addCurve(to: CGPoint(x: 15, y: 85), control1: CGPoint(x: 23, y: 91), control2: CGPoint(x: 19, y: 89))
        p.addCurve(to: CGPoint(x: 9, y: 65), control1: CGPoint(x: 11, y: 81), control2: CGPoint(x: 9, y: 77))
        p.addLine(to: CGPoint(x: 9, y: 35))
        p.addCurve(to: CGPoint(x: 15, y: 15), control1: CGPoint(x: 9, y: 23), control2: CGPoint(x: 11, y: 19))
        p.addCurve(to: CGPoint(x: 35, y: 9), control1: CGPoint(x: 19, y: 11), control2: CGPoint(x: 23, y: 9))
        p.closeSubpath()
        guard inset > 0 else { return p }
        let f = 1 - 2 * inset / 82
        var t = CGAffineTransform(a: f, b: 0, c: 0, d: f, tx: 50 * (1 - f), ty: 50 * (1 - f))
        return p.copy(using: &t) ?? p
    }

    private static func drawRocket(_ ctx: CGContext, _ s: CGFloat) {
        ctx.saveGState(); defer { ctx.restoreGState() }
        ctx.translateBy(x: 50, y: 49); ctx.rotate(by: .pi * 0.235); ctx.translateBy(x: -50, y: -49)
        let sil = CGMutablePath()
        sil.move(to: CGPoint(x: 50, y: 15))
        sil.addCurve(to: CGPoint(x: 61, y: 49), control1: CGPoint(x: 58, y: 22), control2: CGPoint(x: 64, y: 35))
        sil.addCurve(to: CGPoint(x: 69, y: 69), control1: CGPoint(x: 66, y: 55), control2: CGPoint(x: 69, y: 61))
        sil.addQuadCurve(to: CGPoint(x: 68, y: 69.6), control: CGPoint(x: 69.2, y: 70.3))
        sil.addQuadCurve(to: CGPoint(x: 55.9, y: 62), control: CGPoint(x: 63, y: 64))
        sil.addQuadCurve(to: CGPoint(x: 53.9, y: 65.6), control: CGPoint(x: 55, y: 64.9))
        sil.addLine(to: CGPoint(x: 46.1, y: 65.6))
        sil.addQuadCurve(to: CGPoint(x: 44.1, y: 62), control: CGPoint(x: 45, y: 64.9))
        sil.addQuadCurve(to: CGPoint(x: 32, y: 69.6), control: CGPoint(x: 37, y: 64))
        sil.addQuadCurve(to: CGPoint(x: 31, y: 69), control: CGPoint(x: 30.8, y: 70.3))
        sil.addCurve(to: CGPoint(x: 39, y: 49), control1: CGPoint(x: 31, y: 61), control2: CGPoint(x: 34, y: 55))
        sil.addCurve(to: CGPoint(x: 50, y: 15), control1: CGPoint(x: 36, y: 35), control2: CGPoint(x: 42, y: 22))
        sil.closeSubpath()
        let flame = CGMutablePath()
        flame.move(to: CGPoint(x: 46, y: 69))
        flame.addCurve(to: CGPoint(x: 49.5, y: 83.5), control1: CGPoint(x: 43.7, y: 73), control2: CGPoint(x: 45, y: 78.8))
        flame.addQuadCurve(to: CGPoint(x: 54, y: 69), control: CGPoint(x: 56, y: 77.4))
        flame.addQuadCurve(to: CGPoint(x: 50.7, y: 75), control: CGPoint(x: 53, y: 73.3))
        flame.addQuadCurve(to: CGPoint(x: 46, y: 69), control: CGPoint(x: 47, y: 72.6))
        flame.closeSubpath(); sil.addPath(flame)

        let win = CGPath(ellipseIn: CGRect(x: 44.7, y: 29.7, width: 10.6, height: 10.6), transform: nil)
        let a0 = CGPoint(x: 31, y: 42), a1 = CGPoint(x: 69, y: 51)
        dropShadow(ctx, sil, 1.3, 1.8, s, 0x182126, 0.44)
        paint(ctx, sil, [color(0x34424A), color(0x202B30), color(0x11171B)], a0, a1)
        ctx.saveGState(); ctx.translateBy(x: -0.55, y: -0.75)
        paint(ctx, sil, [color(0x293438), color(0x59666A), color(0x3C484D), color(0x20272B)], a0, a1)
        bevel(ctx, sil, 0.82, [color(0xC4D5D7, 0.48), color(0x839395, 0.13), color(0x0A0E10, 0.52)], CGPoint(x: 40, y: 25), CGPoint(x: 60, y: 74))
        paint(ctx, win, [color(0x3A4A50), color(0x151E22)], CGPoint(x: 45, y: 30), CGPoint(x: 55, y: 40))
        paint(ctx, CGPath(ellipseIn: win.boundingBox.insetBy(dx: 0.9, dy: 0.9), transform: nil),
              [color(0x7C929A), color(0xACC1C8), color(0xDBE7E8)], CGPoint(x: 45, y: 31), CGPoint(x: 52, y: 39))
        ctx.restoreGState()
    }

    private static func drawGrid(_ ctx: CGContext, _ dark: Bool, _ s: CGFloat) {
        let search = rrect(CGRect(x: 22, y: 24.5, width: 56, height: 15), 7.5)
        let s0 = CGPoint(x: 50, y: 24.5), s1 = CGPoint(x: 50, y: 39.5)
        dropShadow(ctx, search, 0.65, 0.85, s, 0x141418, dark ? 0.36 : 0.14)
        paint(ctx, search, [color(dark ? 0x656563 : 0x999997), color(dark ? 0x515151 : 0xA8A8A7), color(dark ? 0x424242 : 0xBDBDBB)], s0, s1)
        bevel(ctx, search, 2, [color(0xFFFFFF, 0.48), color(0xFFFFFF, 0.18), color(0xFFFFFF, dark ? 0.19 : 0.46)], s0, s1)
        ctx.setStrokeColor(color(0xFFFFFF, 0.96)); ctx.setLineWidth(1.32); ctx.setLineCap(.round)
        ctx.strokeEllipse(in: CGRect(x: 26.55, y: 27.55, width: 5.8, height: 5.8))
        ctx.move(to: CGPoint(x: 31.55, y: 32.55)); ctx.addLine(to: CGPoint(x: 34.45, y: 35.35)); ctx.strokePath()

        let tones: [([UInt32], [UInt32])] = [
            ([0xFFC588, 0xFFA247, 0xFE872B], [0xFFB667, 0xFF9B38, 0xEC7616]),
            ([0xFF99D5, 0xFC61B2, 0xF44399], [0xFF8DCB, 0xF34FA8, 0xD93687]),
            ([0x51EED1, 0x03DCB2, 0x03BA97], [0x37E9C5, 0x06CFAA, 0x009D85]),
            ([0xE9B7FF, 0xDB99FA, 0xC77DF0], [0xCB9BEE, 0xA672CA, 0x8350A9]),
            ([0x8DDEFD, 0x56C7FA, 0x33A9ED], [0x73CEF7, 0x389CD0, 0x1475AD]),
            ([0xCBCBCA, 0xAEAEAC, 0x9C9C9A], [0xA5A5A2, 0x828280, 0x61615F])
        ]
        for (i, t) in tones.enumerated() {
            let rect = CGRect(x: 23.8 + CGFloat(i % 3) * 19.35, y: 44.95 + CGFloat(i / 3) * 17.5, width: 13.7, height: 13.7)
            drawGlass(ctx, rect, 3.3, dark ? t.1 : t.0, 1, dark, s, false)
        }
    }

    private static func drawLayers(_ ctx: CGContext, _ dark: Bool, _ s: CGFloat) {
        let pal: [[UInt32]] = dark
            ? [[0xFF8AC4, 0xF456A0, 0xAD2E67], [0xB2A1F0, 0x9870D8, 0x653DAA], [0x57D8FA, 0x08A9E8, 0x007EBB]]
            : [[0xFF94CB, 0xFF66AF, 0xF94296], [0xB8A6F6, 0x9B76E0, 0x8254D1], [0x4AD1FB, 0x0BAEF2, 0x0088D7]]
        for (i, stops) in pal.enumerated() {
            let off = CGFloat(i) * 11.4
            drawGlass(ctx, CGRect(x: 19.4 + off, y: 42.3 - off, width: 38.4, height: 38.4), 10.4, stops, i == 0 ? 0.97 : 0.87, dark, s, true)
        }
    }

    private static func drawGlass(_ ctx: CGContext, _ rect: CGRect, _ r: CGFloat, _ cols: [UInt32], _ op: CGFloat, _ dark: Bool, _ s: CGFloat, _ layered: Bool) {
        let shape = rrect(rect, r), hi = CGPoint(x: rect.minX + rect.width * 0.18, y: rect.minY), lo = CGPoint(x: rect.minX + rect.width * 0.65, y: rect.maxY)
        dropShadow(ctx, shape, layered ? 2.2 : 1, layered ? 3.4 : 1.8, s, dark ? 0x05030A : cols[2], dark ? 0.55 : 0.31)
        if layered { dropShadow(ctx, shape, 0.85, 1.25, s, dark ? 0x140A24 : 0x573484, dark ? 0.37 : 0.19) }
        paint(ctx, shape, cols.map { color($0, op) }, hi, lo)
        glow(ctx, shape, hi, rect.width * 0.71, 0xFFFFFF, 0.29)
        bevel(ctx, shape, layered ? 1.65 : 1.6, [color(0xFFFFFF, dark ? 0.46 : 0.64), color(0xFFFFFF, 0.08), color(cols[2], 0.53)], hi, lo)
    }

    private static func bevel(_ ctx: CGContext, _ shape: CGPath, _ w: CGFloat, _ cols: [CGColor], _ a: CGPoint, _ b: CGPoint) {
        ctx.saveGState(); ctx.addPath(shape); ctx.clip()
        paint(ctx, shape.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 1), cols, a, b)
        ctx.restoreGState()
    }

    private static func glow(_ ctx: CGContext, _ shape: CGPath, _ c: CGPoint, _ r: CGFloat, _ tint: UInt32, _ op: CGFloat) {
        let g = CGGradient(colorsSpace: colorSpace, colors: [color(tint, op), color(tint, 0)] as CFArray, locations: nil)!
        ctx.saveGState(); ctx.addPath(shape); ctx.clip()
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
        ctx.restoreGState()
    }

    private static func rrect(_ r: CGRect, _ rad: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil) }

    private static func dropShadow(_ ctx: CGContext, _ path: CGPath, _ off: CGFloat, _ blur: CGFloat, _ s: CGFloat, _ tint: UInt32, _ op: CGFloat) {
        ctx.saveGState()
        ctx.addRect(CGRect(x: -100, y: -100, width: 300, height: 300)); ctx.addPath(path); ctx.clip(using: .evenOdd)
        ctx.setShadow(offset: CGSize(width: 0, height: -off * s), blur: blur * s, color: color(tint, op))
        ctx.setFillColor(color(0)); ctx.addPath(path); ctx.fillPath()
        ctx.restoreGState()
    }

    private static func paint(_ ctx: CGContext, _ path: CGPath, _ cols: [CGColor], _ a: CGPoint, _ b: CGPoint) {
        let g = CGGradient(colorsSpace: colorSpace, colors: cols as CFArray, locations: nil)!
        ctx.saveGState(); ctx.addPath(path); ctx.clip()
        ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    private static func color(_ rgb: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: colorSpace, components: [CGFloat((rgb >> 16) & 0xFF) / 255, CGFloat((rgb >> 8) & 0xFF) / 255, CGFloat(rgb & 0xFF) / 255, a])!
    }
}
