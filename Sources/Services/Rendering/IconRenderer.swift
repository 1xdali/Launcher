import Accelerate
import AppKit
import CoreGraphics
import CoreImage
import ImageIO
import simd
import UniformTypeIdentifiers

/// High-DPI icon renderer supporting Default and Clear (iOS 26 Liquid Glass) styles,
/// live Clock/Calendar/Dock icons, and custom wallpapers with bounded memory & cached masks.
final class IconRenderer {
    static let shared = IconRenderer()

    private let cache = NSCache<NSString, NSImage>()
    private let wallpaperCache = NSCache<NSURL, CGImage>()
    private let wallpaperQueue = DispatchQueue(label: "Launcher.wallpaper", qos: .userInitiated)
    private lazy var wallpaperContext = CIContext()
    private var wallpaperCallbacks: [URL: [(CGImage?) -> Void]] = [:]
    private let renderSize = NSSize(width: 192, height: 192)
    private let maskLock = NSLock()
    private var maskCache: [Int: (outer: [UInt8], inner: [UInt8])] = [:]
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let graySpace = CGColorSpaceCreateDeviceGray()
    private static let weekdayFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE"; return f }()
    private static let dayFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "d"; return f }()
    private static let dayKeyFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()

    private init() {
        cache.countLimit = 180
        // Keep both styles for a full Retina page ready for repeated switches.
        cache.totalCostLimit = 32 * 1024 * 1024
        wallpaperCache.countLimit = 3
        wallpaperCache.totalCostLimit = 16 * 1024 * 1024
    }

    func clearCache() {
        cache.removeAllObjects()
    }

    func purgeTransientCaches() {
        cache.removeAllObjects()
        wallpaperCache.removeAllObjects()
        maskLock.lock()
        maskCache.removeAll()
        maskLock.unlock()
    }

    // MARK: - Custom Background Images

    func loadWallpaper(at url: URL, isDesktop: Bool, completion: @escaping (CGImage?) -> Void) {
        if let image = wallpaperCache.object(forKey: url as NSURL) { completion(image); return }
        if wallpaperCallbacks[url] != nil { wallpaperCallbacks[url]?.append(completion); return }
        wallpaperCallbacks[url] = [completion]
        let maxPixels = Int(NSScreen.screens.map { max($0.frame.width, $0.frame.height) * $0.backingScaleFactor }.max() ?? 2560)
        wallpaperQueue.async {
            let decoded = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap {
                CGImageSourceCreateThumbnailAtIndex($0, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: isDesktop ? 960 : min(3072, max(1440, maxPixels))
                ] as CFDictionary)
            }
            let image = isDesktop ? decoded.map(self.renderDesktopWallpaper) : decoded
            DispatchQueue.main.async {
                if let image { self.wallpaperCache.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height) }
                self.wallpaperCallbacks.removeValue(forKey: url)?.forEach { $0(image) }
            }
        }
    }

    private func renderDesktopWallpaper(_ image: CGImage) -> CGImage {
        let source = CIImage(cgImage: image)
        let blurred = source.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 1.18,
            kCIInputContrastKey: 1.02
        ]).clampedToExtent().applyingGaussianBlur(sigma: source.extent.width * 0.028)
        return wallpaperContext.createCGImage(blurred, from: source.extent) ?? image
    }

    // MARK: - Custom Launcher Dock Icons

    func renderDockIcon(style: DockIconStyle, darkVariant: Bool, size: CGFloat = 256) -> NSImage {
        let pointSize = NSSize(width: size, height: size)
        let image = NSImage(size: pointSize)
        for scale: CGFloat in [1, 2] {
            let px = max(1, Int((size * scale).rounded()))
            let raster = (style == .grid ? DockIconArtwork.renderSystemGrid(darkVariant: darkVariant, pixels: px) : nil)
                ?? DockIconArtwork.render(style: style, darkVariant: darkVariant, pixels: px)
            if let raster {
                let rep = NSBitmapImageRep(cgImage: raster)
                rep.size = pointSize
                image.addRepresentation(rep)
            }
        }
        return image
    }

    // MARK: - App & Folder Icon Rendering

    func baseIcon(for app: AppItem) -> NSImage {
        let url = URL(fileURLWithPath: app.path)
        if ProtectedFolders.contains(url) { return NSWorkspace.shared.icon(for: .applicationBundle) }
        return NSWorkspace.shared.icon(forFile: app.path)
    }

    func cachedIcon(for app: AppItem, style: IconStyle, liveEnabled: Bool = true,
                    pointSize: CGFloat = 192, scale: CGFloat = 2) -> NSImage? {
        if liveEnabled && app.bundleIdentifier == "com.apple.clock" { return nil }
        let pixels = pixelSide(pointSize: pointSize, scale: scale)
        let reduce = style == .clear && NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        if liveEnabled && app.bundleIdentifier == "com.apple.iCal" {
            let key = "cal|\(Self.dayKeyFmt.string(from: Date()))|\(style.rawValue)|\(pixels)|\(reduce)" as NSString
            return cache.object(forKey: key)
        }
        let key = "\(app.path)|\(style.rawValue)|\(pixels)|\(reduce)" as NSString
        return cache.object(forKey: key)
    }

    func icon(for app: AppItem, style: IconStyle, liveEnabled: Bool = true,
              pointSize: CGFloat = 192, scale: CGFloat = 2) -> NSImage {
        if liveEnabled {
            if app.bundleIdentifier == "com.apple.clock" { return renderLiveClockIcon(style: style, pointSize: pointSize, scale: scale) }
            if app.bundleIdentifier == "com.apple.iCal" { return renderLiveCalendarIcon(style: style, pointSize: pointSize, scale: scale) }
        }
        let pixels = pixelSide(pointSize: pointSize, scale: scale)
        let reduce = style == .clear && NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let key = "\(app.path)|\(style.rawValue)|\(pixels)|\(reduce)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let base = baseIcon(for: app)
        let styled = rasterIcon(pointSize: pointSize, pixels: pixels) { ctx in
            let canvas = CGRect(origin: .zero, size: renderSize)
            if style == .standard {
                base.draw(in: canvas, from: .zero, operation: .sourceOver, fraction: 1)
            } else {
                drawClearPlate(ctx, reduce: reduce)
                // Extract coverage above the output resolution so diagonal edges keep subpixel detail.
                let glyphSide = min(432, max(128, pixels + pixels / 2))
                if let glyph = renderClearGlyph(base, side: glyphSide, reduce: reduce) {
                    ctx.saveGState()
                    ctx.addPath(iconPlatePath(iconPlateRect))
                    ctx.clip()
                    ctx.setShadow(offset: CGSize(width: 0, height: -1.8), blur: 6.5, color: NSColor(white: 0, alpha: 0.25).cgColor)
                    ctx.draw(glyph, in: canvas)
                    ctx.restoreGState()
                }
            }
        } ?? base
        cache.setObject(styled, forKey: key, cost: pixels * pixels * 4)
        return styled
    }

    func folderIcon(for folder: FolderItem, style: IconStyle, liveEnabled: Bool = true,
                    pointSize: CGFloat = 192, scale: CGFloat = 2) -> NSImage {
        folderIcon(apps: Array(folder.apps.prefix(9)), style: style, liveEnabled: liveEnabled, pointSize: pointSize, scale: scale)
    }

    func folderIcon(apps: [AppItem], style: IconStyle, liveEnabled: Bool,
                    pointSize: CGFloat, scale: CGFloat, thumbnailsOnly: Bool = false) -> NSImage {
        let pixels = pixelSide(pointSize: pointSize, scale: scale)
        let reduce = style == .clear && NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let hasClock = liveEnabled && apps.prefix(9).contains { $0.bundleIdentifier == "com.apple.clock" }
        let key = ("folder|\(apps.prefix(9).map(\.path).joined(separator: ","))|\(style.rawValue)|\(pixels)|\(thumbnailsOnly)|\(reduce)") as NSString
        if !hasClock, let cached = cache.object(forKey: key) { return cached }

        let img = rasterIcon(pointSize: pointSize, pixels: pixels) { ctx in
            if !thumbnailsOnly { drawFolderPlate(style: style, ctx: ctx) }
            let r = iconPlateRect, pad: CGFloat = 14, sp: CGFloat = 6
            let cell = (r.width - pad * 2 - sp * 2) / 3
            for (i, app) in apps.prefix(9).enumerated() {
                let x = r.minX + pad + CGFloat(i % 3) * (cell + sp)
                let y = r.maxY - pad - CGFloat(i / 3 + 1) * cell - CGFloat(i / 3) * sp
                icon(for: app, style: style, liveEnabled: liveEnabled,
                     pointSize: cell * pointSize / renderSize.width, scale: scale)
                    .draw(in: CGRect(x: x, y: y, width: cell, height: cell), from: .zero, operation: .sourceOver, fraction: 1)
            }
        } ?? NSImage(size: NSSize(width: pointSize, height: pointSize))
        if !hasClock { cache.setObject(img, forKey: key, cost: pixels * pixels * 4) }
        return img
    }

    private var iconPlateRect: CGRect { CGRect(x: 18.5, y: 18.5, width: 155, height: 155) }
    private func iconPlatePath(_ r: CGRect) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: r.width * 0.226, cornerHeight: r.width * 0.226, transform: nil)
    }

    private func drawFolderPlate(style: IconStyle, ctx: CGContext) {
        if style == .clear {
            drawClearPlate(ctx, reduce: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
            return
        }
        let r = iconPlateRect, path = iconPlatePath(r)
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        NSColor(white: 1, alpha: 0.22).setFill(); ctx.fill(r)
        if let g = CGGradient(colorsSpace: Self.sRGB, colors: [NSColor(white: 1, alpha: 0.26).cgColor, NSColor(white: 1, alpha: 0.04).cgColor] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
        }
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path); NSColor(white: 1, alpha: 0.42).setStroke(); ctx.setLineWidth(1.8); ctx.strokePath()
        ctx.restoreGState()
    }

    private func pixelSide(pointSize: CGFloat, scale: CGFloat) -> Int { max(1, Int(ceil(pointSize * scale))) }

    private func rasterIcon(pointSize: CGFloat, pixels: Int, draw: (CGContext) -> Void) -> NSImage? {
        guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: Self.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let s = CGFloat(pixels) / renderSize.width
        ctx.scaleBy(x: s, y: s)
        let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = gc
        gc.imageInterpolation = .high
        draw(ctx)
        guard let cg = ctx.makeImage() else { return nil }
        let size = NSSize(width: pointSize, height: pointSize)
        let rep = NSBitmapImageRep(cgImage: cg); rep.size = size
        let out = NSImage(size: size); out.cacheMode = .never; out.addRepresentation(rep)
        return out
    }

    // MARK: - Clear (iOS 26 Liquid Glass)

    private func drawClearPlate(_ ctx: CGContext, reduce: Bool) {
        let r = iconPlateRect, path = iconPlatePath(r)
        ctx.saveGState(); ctx.addPath(path); ctx.clip()
        if reduce {
            NSColor(white: 0.26, alpha: 1).setFill(); ctx.fill(r)
        } else {
            if let g = CGGradient(colorsSpace: Self.sRGB, colors: [NSColor(white: 1, alpha: 0.08).cgColor, NSColor(white: 0, alpha: 0.08).cgColor, NSColor(white: 0, alpha: 0.16).cgColor] as CFArray, locations: [0, 0.48, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
            }
            if let g = CGGradient(colorsSpace: Self.sRGB, colors: [NSColor(white: 1, alpha: 0.16).cgColor, NSColor(white: 1, alpha: 0.03).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 0.45, 1]) {
                let c = CGPoint(x: r.minX + r.width * 0.18, y: r.maxY - r.height * 0.14)
                ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r.width * 0.88, options: [])
            }
            if let g = CGGradient(colorsSpace: Self.sRGB, colors: [NSColor(white: 1, alpha: 0.10).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1]) {
                let c = CGPoint(x: r.maxX - r.width * 0.16, y: r.minY + r.height * 0.14)
                ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r.width * 0.62, options: [])
            }
            ctx.saveGState(); ctx.addPath(path); ctx.setLineWidth(6.5); ctx.replacePathWithStrokedPath(); ctx.clip()
            NSColor(white: 0, alpha: 0.10).setFill(); ctx.fill(r); ctx.restoreGState()
        }
        ctx.restoreGState()

        ctx.saveGState(); ctx.addPath(path); ctx.clip(); ctx.addPath(path)
        ctx.setLineWidth(reduce ? 2.4 : 2.5); ctx.replacePathWithStrokedPath(); ctx.clip()
        let rim = [
            NSColor(white: 1, alpha: reduce ? 0.34 : 0.60).cgColor,
            NSColor(white: 1, alpha: reduce ? 0.16 : 0.20).cgColor,
            NSColor(white: 1, alpha: reduce ? 0.10 : 0.12).cgColor,
            NSColor(white: 1, alpha: reduce ? 0.24 : 0.43).cgColor
        ] as CFArray
        if let g = CGGradient(colorsSpace: Self.sRGB, colors: rim, locations: [0, 0.32, 0.68, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.maxX, y: r.minY), options: [])
        }
        ctx.restoreGState()
    }

    private func cachedMasks(side: Int, plate: CGRect) -> (outer: [UInt8], inner: [UInt8])? {
        maskLock.lock()
        if let hit = maskCache[side] { maskLock.unlock(); return hit }
        maskLock.unlock()
        guard let outer = coverageMask(side: side, path: iconPlatePath(plate)),
              let inner = coverageMask(side: side, path: iconPlatePath(plate.insetBy(dx: plate.width * 0.032, dy: plate.width * 0.032))) else { return nil }
        maskLock.lock()
        if maskCache.count > 8 { maskCache.removeAll() }
        maskCache[side] = (outer, inner)
        maskLock.unlock()
        return (outer, inner)
    }

    private func renderClearGlyph(_ source: NSImage, side: Int, reduce: Bool) -> CGImage? {
        guard side > 8,
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: Self.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gc; gc.imageInterpolation = .high
        source.draw(in: CGRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        let unit = CGFloat(side) / renderSize.width
        let plate = CGRect(x: iconPlateRect.minX * unit, y: iconPlateRect.minY * unit,
                           width: iconPlateRect.width * unit, height: iconPlateRect.height * unit)
        guard let (outer, inner) = cachedMasks(side: side, plate: plate) else { return nil }

        let count = side * side
        var alpha = [Float](repeating: 0, count: count)
        var colors = [SIMD3<Float>](repeating: .zero, count: count)
        var innerTotal = 0, innerCovered = 0
        for i in 0..<count {
            let a = Float(bytes[i * 4 + 3]) * (1 / 255)
            alpha[i] = a
            if a > 0 {
                let o = i * 4
                colors[i] = SIMD3(Float(bytes[o]), Float(bytes[o + 1]), Float(bytes[o + 2])) / (255 * a)
            }
            if inner[i] > 127 { innerTotal += 1; if a > 0.85 { innerCovered += 1 } }
        }
        let fullBleed = innerTotal > 0 && Float(innerCovered) / Float(innerTotal) > 0.88
        let lumaW = SIMD3<Float>(0.2126, 0.7152, 0.0722)
        let top = Int(CGFloat(side) - plate.maxY), bottom = Int(CGFloat(side) - plate.minY)
        let left = Int(plate.minX), right = Int(plate.maxX)
        let bY = max(2, (bottom - top) / 8), bX = max(2, (right - left) / 8)
        let bgTL = bgColor(colors, alpha, inner, side, (left + bX / 2)...(left + bX * 2), (top + bY / 2)...(top + bY * 2))
        let bgTR = bgColor(colors, alpha, inner, side, (right - bX * 2)...(right - bX / 2), (top + bY / 2)...(top + bY * 2))
        let bgBL = bgColor(colors, alpha, inner, side, (left + bX / 2)...(left + bX * 2), (bottom - bY * 2)...(bottom - bY / 2))
        let bgBR = bgColor(colors, alpha, inner, side, (right - bX * 2)...(right - bX / 2), (bottom - bY * 2)...(bottom - bY / 2))

        var fg = [Float](repeating: 0, count: count)
        var luma = [Float](repeating: 0, count: count)
        var strong: [Float] = []; strong.reserveCapacity(count / 4)
        let pW = Float(max(1, right - left)), pH = Float(max(1, bottom - top))
        for y in 0..<side {
            let v = min(1, max(0, Float(y - top) / pH))
            let lCol = bgTL + (bgBL - bgTL) * v, rCol = bgTR + (bgBR - bgTR) * v
            for x in 0..<side {
                let i = y * side + x
                guard outer[i] > 0, alpha[i] > 0 else { continue }
                let u = min(1, max(0, Float(x - left) / pW))
                let bg = lCol + (rCol - lCol) * u
                let orig = colors[i], l = simd_dot(orig, lumaW)
                luma[i] = l
                let f: Float = fullBleed
                    ? smooth((max(abs(l - simd_dot(bg, lumaW)), simd_length(orig - bg) * 0.78) - 0.085) / 0.19) * (Float(inner[i]) / 255) * alpha[i]
                    : alpha[i] * smooth(alpha[i] / 0.42) * (Float(outer[i]) / 255)
                fg[i] = f
                if f > 0.65 { strong.append(l) }
            }
        }
        guard strong.count > 8 else { return nil }
        strong.sort()
        let lo = strong[strong.count / 20], hi = strong[strong.count - 1 - strong.count / 20]
        let range = hi - lo, multi = range >= 0.22

        for y in 0..<side {
            let sheen = 1.0 - (Float(y) / Float(max(1, side - 1))) * 0.12
            for x in 0..<side {
                let i = y * side + x, o = i * 4, f = fg[i]
                guard f > 0.002 else { bytes[o] = 0; bytes[o + 1] = 0; bytes[o + 2] = 0; bytes[o + 3] = 0; continue }
                let tone = multi ? glyphTone(at: i, side: side, coverage: fg, luma: luma) : hi
                let norm = multi ? min(1, max(0, (tone - lo) / range)) : 1
                let gray = (multi ? (0.56 + 0.43 * norm) : 0.94) * sheen
                let a = (reduce ? f : f * (multi ? (0.74 + 0.22 * norm) : 0.92)) * 255
                bytes[o] = UInt8(max(0, min(255, (gray * a).rounded())))
                bytes[o + 1] = UInt8(max(0, min(255, (gray * 0.996 * a).rounded())))
                bytes[o + 2] = UInt8(max(0, min(255, (gray * 0.988 * a).rounded())))
                bytes[o + 3] = UInt8(max(0, min(255, a.rounded())))
            }
        }
        return antialiasedGlyph(in: ctx, side: side) ?? ctx.makeImage()
    }

    // At a silhouette, use the tone just inside the artwork to suppress bright source fringes.
    private func glyphTone(at index: Int, side: Int, coverage: [Float], luma: [Float]) -> Float {
        let x = index % side, y = index / side
        guard x >= 3, x < side - 3, y >= 3, y < side - 3 else { return luma[index] }

        func interiorCoverage(at i: Int) -> Float {
            min(coverage[i], coverage[i - 1], coverage[i + 1], coverage[i - side], coverage[i + side])
        }

        let localCoverage = interiorCoverage(at: index)
        guard localCoverage < 0.95 else { return luma[index] }

        var totalTone: Float = 0, totalWeight: Float = 0
        for dy in [-2, 0, 2] {
            for dx in [-2, 0, 2] {
                let nearby = index + dy * side + dx
                let weight = max(0, interiorCoverage(at: nearby) - localCoverage)
                totalTone += luma[nearby] * weight
                totalWeight += weight
            }
        }
        guard totalWeight > 0 else { return luma[index] }
        let interiorTone = totalTone / totalWeight
        return luma[index] - max(0, luma[index] - interiorTone) * (1 - localCoverage)
    }

    // Filter the premultiplied glyph without softening the glass plate.
    private func antialiasedGlyph(in glyph: CGContext, side: Int) -> CGImage? {
        guard let filtered = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                       space: Self.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var input = vImage_Buffer(data: glyph.data, height: vImagePixelCount(side), width: vImagePixelCount(side), rowBytes: glyph.bytesPerRow)
        var output = vImage_Buffer(data: filtered.data, height: vImagePixelCount(side), width: vImagePixelCount(side), rowBytes: filtered.bytesPerRow)
        let kernel: [Int16] = [1, 2, 1, 2, 8, 2, 1, 2, 1]
        let result = vImageConvolve_ARGB8888(&input, &output, nil, 0, 0, kernel, 3, 3, 20, nil, vImage_Flags(kvImageEdgeExtend))
        return result == kvImageNoError ? filtered.makeImage() : nil
    }

    private func smooth(_ v: Float) -> Float { let t = min(1, max(0, v)); return t * t * (3 - 2 * t) }

    private func coverageMask(side: Int, path: CGPath) -> [UInt8]? {
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                  space: Self.graySpace, bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1); ctx.addPath(path); ctx.fillPath()
        return Array(UnsafeBufferPointer(start: data, count: side * side))
    }

    private func bgColor(_ colors: [SIMD3<Float>], _ alpha: [Float], _ mask: [UInt8], _ side: Int,
                         _ xr: ClosedRange<Int>, _ yr: ClosedRange<Int>) -> SIMD3<Float> {
        var samples: [SIMD3<Float>] = []
        for r in stride(from: max(0, yr.lowerBound), through: min(side - 1, max(yr.lowerBound, yr.upperBound)), by: 2) {
            for c in stride(from: max(0, xr.lowerBound), through: min(side - 1, max(xr.lowerBound, xr.upperBound)), by: 2) {
                let i = r * side + c
                if alpha[i] > 0.85 && mask[i] > 127 { samples.append(colors[i]) }
            }
        }
        guard !samples.isEmpty else { return SIMD3(repeating: 0.5) }
        let m = samples.count / 2
        return SIMD3(samples.map(\.x).sorted()[m], samples.map(\.y).sorted()[m], samples.map(\.z).sorted()[m])
    }

    // MARK: - Live Clock & Calendar Icons

    func renderLiveClockIcon(style: IconStyle, pointSize: CGFloat, scale: CGFloat) -> NSImage {
        rasterIcon(pointSize: pointSize, pixels: pixelSide(pointSize: pointSize, scale: scale)) { ctx in
            let r = iconPlateRect, clear = style == .clear
            if clear { drawClearPlate(ctx, reduce: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) }
            ctx.saveGState(); ctx.addPath(iconPlatePath(r)); ctx.clip()
            if clear { ctx.setShadow(offset: CGSize(width: 0, height: -1.6), blur: 5, color: NSColor(white: 0, alpha: 0.22).cgColor) }
            else { NSColor(white: 0.96, alpha: 1).setFill(); ctx.fill(r) }
            let dial = r.insetBy(dx: 12, dy: 12)
            (clear ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0.99, alpha: 1)).setFill(); ctx.fillEllipse(in: dial)
            let c = CGPoint(x: dial.midX, y: dial.midY), rad = dial.width / 2
            let tickC = clear ? NSColor(white: 0.97, alpha: 0.92) : NSColor(white: 0.15, alpha: 1)
            let handC = clear ? NSColor(white: 0.97, alpha: 0.96) : NSColor(white: 0.10, alpha: 1)
            let secC = clear ? NSColor(white: 0.97, alpha: 0.70) : NSColor.systemOrange
            for i in 0..<12 {
                let a = CGFloat(i) * (.pi / 6), maj = i % 3 == 0
                ctx.beginPath()
                ctx.move(to: CGPoint(x: c.x + sin(a) * (rad - (maj ? 16 : 11)), y: c.y + cos(a) * (rad - (maj ? 16 : 11))))
                ctx.addLine(to: CGPoint(x: c.x + sin(a) * (rad - 6), y: c.y + cos(a) * (rad - 6)))
                tickC.withAlphaComponent(maj ? 0.95 : 0.55).setStroke(); ctx.setLineWidth(maj ? 3.2 : 2); ctx.setLineCap(.round); ctx.strokePath()
            }
            let comp = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: Date())
            let sec = Double(comp.second ?? 0) + Double(comp.nanosecond ?? 0) / 1e9
            let minV = Double(comp.minute ?? 0) + sec / 60
            let hrV = Double((comp.hour ?? 0) % 12) + minV / 60
            func hand(_ a: CGFloat, _ len: CGFloat, _ tail: CGFloat, _ w: CGFloat, _ col: NSColor) {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: c.x - sin(a) * tail, y: c.y - cos(a) * tail))
                ctx.addLine(to: CGPoint(x: c.x + sin(a) * len, y: c.y + cos(a) * len))
                col.setStroke(); ctx.setLineWidth(w); ctx.setLineCap(.round); ctx.strokePath()
            }
            hand(CGFloat(hrV / 12 * 2 * .pi), rad * 0.52, 0, 6, handC)
            hand(CGFloat(minV / 60 * 2 * .pi), rad * 0.74, 0, 4.5, handC)
            hand(CGFloat(sec / 60 * 2 * .pi), rad * 0.80, rad * 0.18, 2.2, secC)
            secC.setFill(); ctx.fillEllipse(in: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9))
            ctx.restoreGState()
        } ?? NSImage(size: NSSize(width: pointSize, height: pointSize))
    }

    private func renderLiveCalendarIcon(style: IconStyle, pointSize: CGFloat, scale: CGFloat) -> NSImage {
        let now = Date(), pixels = pixelSide(pointSize: pointSize, scale: scale)
        let reduce = style == .clear && NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let key = "cal|\(Self.dayKeyFmt.string(from: now))|\(style.rawValue)|\(pixels)|\(reduce)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let img = rasterIcon(pointSize: pointSize, pixels: pixels) { ctx in
            let r = iconPlateRect, clear = style == .clear
            if clear { drawClearPlate(ctx, reduce: reduce) }
            ctx.saveGState(); ctx.addPath(iconPlatePath(r)); ctx.clip()
            if clear { ctx.setShadow(offset: CGSize(width: 0, height: -1.6), blur: 5, color: NSColor(white: 0, alpha: 0.22).cgColor) }
            else { NSColor(white: 0.99, alpha: 1).setFill(); ctx.fill(r) }
            let para = NSMutableParagraphStyle(); para.alignment = .center
            Self.weekdayFmt.string(from: now).draw(
                in: CGRect(x: r.minX, y: r.maxY - 46, width: r.width, height: 34),
                withAttributes: [.font: NSFont.systemFont(ofSize: 28, weight: .semibold),
                                 .foregroundColor: clear ? NSColor(white: 0.97, alpha: 0.78) : NSColor(srgbRed: 0.95, green: 0.24, blue: 0.22, alpha: 1),
                                 .paragraphStyle: para])
            Self.dayFmt.string(from: now).draw(
                in: CGRect(x: r.minX, y: r.minY + 12, width: r.width, height: 98),
                withAttributes: [.font: NSFont.systemFont(ofSize: 84, weight: clear ? .medium : .regular),
                                 .foregroundColor: clear ? NSColor(white: 0.97, alpha: 0.96) : NSColor(white: 0.14, alpha: 1),
                                 .paragraphStyle: para])
            ctx.restoreGState()
        } ?? NSImage(size: NSSize(width: pointSize, height: pointSize))
        cache.setObject(img, forKey: key, cost: pixels * pixels * 4)
        return img
    }
}
