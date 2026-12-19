import AppKit
import QuartzCore

final class AppTileView: NSView {
    struct IconRequest: Equatable {
        let item: GridItem
        let thumbnailApps: [AppItem]?
        let style: IconStyle
        let liveEnabled: Bool
        let pointSize: CGFloat
        let scale: CGFloat

        func render() -> IconArtwork {
            let renderer = IconRenderer.shared
            switch item {
            case .app(let app):
                return IconArtwork(image: renderer.icon(for: app, style: style, liveEnabled: liveEnabled,
                                                        pointSize: pointSize, scale: scale), thumbnails: nil)
            case .folder(let folder):
                guard let thumbnailApps else {
                    return IconArtwork(image: renderer.folderIcon(for: folder, style: style, liveEnabled: liveEnabled,
                                                                  pointSize: pointSize, scale: scale), thumbnails: nil)
                }
                let plate = renderer.folderIcon(apps: [], style: style, liveEnabled: liveEnabled,
                                                pointSize: pointSize, scale: scale)
                let thumbnails = renderer.folderIcon(apps: thumbnailApps, style: style, liveEnabled: liveEnabled,
                                                     pointSize: pointSize, scale: scale, thumbnailsOnly: true)
                return IconArtwork(image: plate, thumbnails: thumbnails)
            }
        }
    }

    struct IconArtwork {
        let image: NSImage
        let thumbnails: NSImage?
    }

    private static let pixelAlign: AlignmentOptions = [.alignMinXNearest, .alignMinYNearest, .alignWidthNearest, .alignHeightNearest]
    private static let titleFont = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    private static let newAppDotSize: CGFloat = 6

    private static let asyncIconQueue: OperationQueue = { let q = OperationQueue(); q.name = "Launcher.tileIcons"; q.qualityOfService = .userInteractive; q.maxConcurrentOperationCount = 4; return q }()

    let item: GridItem
    var pageIndex = 0
    var itemIndex = 0
    var asyncIconRender = false
    private var pendingAsyncRequest: IconRequest?
    var onAccessibilityPress: (() -> Void)?

    let iconContainer = NSView()
    private let iconImageView = TileIconView(frame: .zero)
    let titleLabel = TileTextView(frame: .zero)
    let badgeView = NSView()
    let badgeLabel = TileTextView(frame: .zero)
    private let newAppDot = NSView()
    let runningDot = NSView()
    let selectionBackdrop = NSView()
    let folderTargetHalo = NSView()

    var isKeyboardSelected = false {
        didSet {
            guard oldValue != isKeyboardSelected else { return }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.14; selectionBackdrop.animator().alphaValue = isKeyboardSelected ? 1 : 0 }
        }
    }

    var isFolderDropTarget = false {
        didSet { if oldValue != isFolderDropTarget { updateFolderTargetState() } }
    }

    private var iconSize: CGFloat = 92
    private let alwaysShowName: Bool
    private var renderedPointSize: CGFloat = 0
    private var renderedScale: CGFloat = 0
    private var renderedStyle: IconStyle?
    private var folderPreview: (page: Int, apps: [AppItem])?
    private var folderThumbnailsClipView: NSView?
    private var folderThumbnails: TileIconView?

    init(item: GridItem, iconSize: CGFloat = 92, alwaysShowName: Bool = false) {
        self.item = item; self.iconSize = iconSize; self.alwaysShowName = alwaysShowName
        super.init(frame: .zero)
        setup()
        refreshAppearance()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func accessibilityPerformPress() -> Bool {
        guard let onAccessibilityPress else { return false }
        onAccessibilityPress(); return true
    }

    private func setup() {
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(item.title)
        wantsLayer = true; layer?.masksToBounds = false

        selectionBackdrop.wantsLayer = true
        selectionBackdrop.layer?.cornerRadius = 20
        selectionBackdrop.layer?.backgroundColor = NSColor(white: 1, alpha: 0.16).cgColor
        selectionBackdrop.layer?.borderWidth = 1
        selectionBackdrop.layer?.borderColor = NSColor(white: 1, alpha: 0.34).cgColor
        selectionBackdrop.alphaValue = 0
        addSubview(selectionBackdrop)

        folderTargetHalo.wantsLayer = true
        folderTargetHalo.layer?.cornerRadius = 24; folderTargetHalo.layer?.cornerCurve = .continuous
        folderTargetHalo.layer?.backgroundColor = NSColor(white: 0, alpha: 0.46).cgColor
        folderTargetHalo.layer?.shadowColor = NSColor.black.cgColor
        folderTargetHalo.layer?.shadowOpacity = 0.62; folderTargetHalo.layer?.shadowRadius = 14; folderTargetHalo.layer?.shadowOffset = .zero
        folderTargetHalo.alphaValue = 0
        addSubview(folderTargetHalo)

        iconContainer.wantsLayer = true; iconContainer.layer?.masksToBounds = false
        addSubview(iconContainer)

        iconImageView.layer?.shadowColor = NSColor.black.cgColor
        iconImageView.layer?.shadowOpacity = 0.34; iconImageView.layer?.shadowRadius = 12
        iconImageView.layer?.shadowOffset = CGSize(width: 0, height: -5)
        iconContainer.addSubview(iconImageView)

        badgeView.wantsLayer = true; updateBadgeColor()
        badgeView.layer?.shadowColor = NSColor.black.cgColor
        badgeView.layer?.shadowOpacity = 0.18; badgeView.layer?.shadowRadius = 2; badgeView.layer?.shadowOffset = CGSize(width: 0, height: -1)
        badgeView.isHidden = true
        iconContainer.addSubview(badgeView)

        badgeLabel.textColor = .white; badgeLabel.alignment = .center; badgeLabel.lineBreakMode = .byTruncatingTail
        badgeView.addSubview(badgeLabel)

        titleLabel.stringValue = item.title; titleLabel.font = Self.titleFont; titleLabel.textColor = .white
        titleLabel.alignment = .center; titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.layer?.shadowColor = NSColor.black.cgColor; titleLabel.layer?.shadowOpacity = 0.65
        titleLabel.layer?.shadowRadius = 3; titleLabel.layer?.shadowOffset = CGSize(width: 0, height: -1)
        addSubview(titleLabel)

        newAppDot.wantsLayer = true; newAppDot.layer?.cornerRadius = Self.newAppDotSize / 2
        newAppDot.layer?.backgroundColor = NSColor(srgbRed: 0.18, green: 0.68, blue: 1, alpha: 1).cgColor
        newAppDot.setAccessibilityElement(false); newAppDot.isHidden = true
        addSubview(newAppDot)

        runningDot.wantsLayer = true; runningDot.layer?.cornerRadius = 2.5
        runningDot.layer?.backgroundColor = NSColor(white: 1, alpha: 0.88).cgColor; runningDot.isHidden = true
        addSubview(runningDot)

        if case .folder = item {
            let clip = NSView()
            clip.wantsLayer = true; clip.layer?.cornerCurve = .continuous; clip.layer?.masksToBounds = true
            if #available(macOS 14.0, *) { clip.clipsToBounds = true }
            iconContainer.addSubview(clip, positioned: .above, relativeTo: iconImageView)
            folderThumbnailsClipView = clip
            let thumbs = TileIconView(); thumbs.isHidden = true; clip.addSubview(thumbs)
            folderThumbnails = thumbs
        }
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { setPressed(false) }; needsLayout = true }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsLayout = true }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateBadgeColor() }

    private func updateBadgeColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance { badgeView.layer?.backgroundColor = NSColor.systemRed.cgColor }
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let showNames = alwaysShowName || LayoutStore.shared.preferences.showAppNames

        iconContainer.frame = backingAlignedRect(NSRect(x: (w - iconSize) / 2, y: (h - iconSize) / 2 + (showNames ? 10 : 0), width: iconSize, height: iconSize), options: Self.pixelAlign)
        iconImageView.frame = iconContainer.bounds
        if let clip = folderThumbnailsClipView, let thumbs = folderThumbnails {
            let cb = iconContainer.bounds, inset = cb.width * (18.5 / 192)
            clip.frame = cb.insetBy(dx: inset, dy: inset)
            thumbs.frame = NSRect(x: -inset, y: -inset, width: cb.width, height: cb.height)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            clip.layer?.cornerRadius = cb.width * (35.0 / 192); clip.layer?.cornerCurve = .continuous; clip.layer?.masksToBounds = true
            CATransaction.commit()
        }
        let pt = iconContainer.bounds.width
        let scale = max(1, window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
        if pt > 0, renderedPointSize != pt || renderedScale != scale { renderIcon(pointSize: pt, scale: scale) }

        let pad = pt * 0.095
        selectionBackdrop.frame = iconContainer.frame.insetBy(dx: pad - 8, dy: pad - 8)
        folderTargetHalo.frame = selectionBackdrop.frame
        folderTargetHalo.layer?.cornerRadius = folderTargetHalo.bounds.width * 0.235

        titleLabel.isHidden = !showNames
        let labelH: CGFloat = 18, visBottom = iconContainer.frame.minY + pad
        let labelY = max(4, floor(visBottom - labelH - 6))
        var labelW = max(0, w - 8)
        var dotY = showNames ? max(1, labelY - 6) : max(2, visBottom - 10)
        if !newAppDot.isHidden {
            let ds = Self.newAppDotSize, gap: CGFloat = 4
            let f: NSRect
            if showNames {
                labelW = min(ceil(titleLabel.intrinsicTextSize.width), max(0, labelW - 2 * (ds + gap)))
                f = NSRect(x: (w - labelW) / 2 - ds - gap, y: labelY + (labelH - ds) / 2, width: ds, height: ds)
            } else {
                let ny = max(10, visBottom - 10); f = NSRect(x: (w - ds) / 2, y: ny, width: ds, height: ds); dotY = ny - 8
            }
            newAppDot.frame = backingAlignedRect(f, options: Self.pixelAlign)
        }
        titleLabel.frame = backingAlignedRect(NSRect(x: (w - labelW) / 2, y: labelY, width: labelW, height: labelH), options: Self.pixelAlign)
        if showNames { titleLabel.renderIfNeeded(scale: scale) }
        runningDot.frame = NSRect(x: floor((w - 5) / 2), y: dotY, width: 5, height: 5)
        if !badgeView.isHidden { layoutBadge(inset: pad, scale: scale) }
    }

    private func layoutBadge(inset: CGFloat, scale: CGFloat) {
        let ib = iconContainer.bounds, visSide = ib.width - inset * 2
        let h = max(18, round(visSide * 0.27))
        let font = NSFont.systemFont(ofSize: round(h * 0.58), weight: .semibold)
        badgeLabel.font = font
        let tw = (badgeLabel.stringValue as NSString).size(withAttributes: [.font: font]).width
        let pad = round(h * 0.23), w = max(h, min(visSide, ceil(tw) + pad * 2))
        let cx = ib.maxX - inset - h * 0.12, cy = ib.maxY - inset - h * 0.12
        badgeView.frame = iconContainer.backingAlignedRect(NSRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h), options: Self.pixelAlign)
        badgeView.layer?.cornerRadius = badgeView.bounds.height / 2
        let lh = ceil(badgeLabel.intrinsicTextSize.height)
        badgeLabel.frame = badgeView.backingAlignedRect(NSRect(x: pad, y: (h - lh) / 2, width: max(1, w - pad * 2), height: lh), options: Self.pixelAlign)
        badgeLabel.renderIfNeeded(scale: scale)
    }

    func updateIconSize(_ newSize: CGFloat) { guard iconSize != newSize else { return }; iconSize = newSize; needsLayout = true }

    func containsInteractivePoint(_ p: NSPoint) -> Bool {
        guard bounds.contains(p) else { return false }
        let ib = iconContainer.frame
        if ib.width > 0, ib.height > 0 {
            let vis = ib.insetBy(dx: max(0, ib.width * 0.095 - 2), dy: max(0, ib.width * 0.095 - 2))
            if vis.contains(p) && NSBezierPath(roundedRect: vis, xRadius: vis.width * 0.225, yRadius: vis.width * 0.225).contains(p) { return true }
        }
        if !titleLabel.isHidden && !titleLabel.stringValue.isEmpty {
            let tw = min(titleLabel.bounds.width, ceil(titleLabel.intrinsicTextSize.width))
            if tw > 0, NSRect(x: titleLabel.frame.midX - tw / 2 - 4, y: titleLabel.frame.minY - 2, width: tw + 8, height: titleLabel.frame.height + 4).contains(p) { return true }
        }
        return false
    }

    var visiblePlateFrameInSelf: NSRect {
        let ib = iconContainer.frame, inset = ib.width * (18.5 / 192)
        return ib.insetBy(dx: inset, dy: inset)
    }

    func refreshAppearance() {
        pendingAsyncRequest = nil
        renderedPointSize = 0
        titleLabel.isHidden = !(alwaysShowName || LayoutStore.shared.preferences.showAppNames)
        refreshIndicators()
        needsLayout = true
    }

    private func renderIcon(pointSize: CGFloat, scale: CGFloat) {
        let request = makeIconRequest(style: LayoutStore.shared.preferences.iconStyle, pointSize: pointSize, scale: scale)
        if asyncIconRender, case .app(let app) = item {
            if let hit = IconRenderer.shared.cachedIcon(for: app, style: request.style, liveEnabled: request.liveEnabled, pointSize: pointSize, scale: scale) {
                displayIcon(IconArtwork(image: hit, thumbnails: nil), for: request)
                return
            }
            renderedPointSize = pointSize; renderedScale = scale; renderedStyle = request.style
            pendingAsyncRequest = request
            Self.asyncIconQueue.addOperation { [weak self] in
                let artwork = autoreleasepool { request.render() }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.pendingAsyncRequest == request else { return }
                    self.displayIcon(artwork, for: request)
                }
            }
            return
        }
        displayIcon(request.render(), for: request)
    }

    func iconStyleRequest(_ style: IconStyle) -> IconRequest? {
        guard renderedPointSize > 0, renderedStyle != style else { return nil }
        return makeIconRequest(style: style, pointSize: renderedPointSize, scale: renderedScale)
    }

    func applyPreparedIcon(_ artwork: IconArtwork, for request: IconRequest) {
        guard iconStyleRequest(request.style) == request else { return }
        displayIcon(artwork, for: request)
    }

    private func makeIconRequest(style: IconStyle, pointSize: CGFloat, scale: CGFloat) -> IconRequest {
        var thumbnailApps: [AppItem]?
        if case .folder(let folder) = item, folderThumbnails != nil {
            thumbnailApps = folderPreview?.apps ?? Array(folder.apps.prefix(9))
        }
        return IconRequest(item: item, thumbnailApps: thumbnailApps, style: style,
                           liveEnabled: LayoutStore.shared.preferences.showLiveIcons, pointSize: pointSize, scale: scale)
    }

    private func displayIcon(_ artwork: IconArtwork, for request: IconRequest) {
        pendingAsyncRequest = nil
        if let thumbnails = artwork.thumbnails {
            folderThumbnails?.setImage(thumbnails, scale: request.scale)
            folderThumbnails?.isHidden = false
        }
        iconImageView.setImage(artwork.image, scale: request.scale)
        renderedPointSize = request.pointSize
        renderedScale = request.scale
        renderedStyle = request.style
    }

    private func folderThumbnailImage(apps: [AppItem], pointSize: CGFloat, scale: CGFloat) -> NSImage {
        let prefs = LayoutStore.shared.preferences
        return IconRenderer.shared.folderIcon(apps: apps, style: prefs.iconStyle, liveEnabled: prefs.showLiveIcons, pointSize: pointSize, scale: scale, thumbnailsOnly: true)
    }

    func previewFolderEnd(reservingSlot: Bool, excluding excludedIndex: Int? = nil) {
        guard case .folder(let folder) = item else { return }
        var apps = folder.apps
        if let excludedIndex, apps.indices.contains(excludedIndex) { apps.remove(at: excludedIndex) }
        let page = reservingSlot ? apps.count / 9 : max(0, apps.count - 1) / 9
        setFolderPreview(page: page, apps: Array(apps.dropFirst(page * 9).prefix(9)))
    }

    func restoreFolderPreview() {
        guard case .folder(let folder) = item, folderPreview != nil else { return }
        setFolderPreview(page: 0, apps: Array(folder.apps.prefix(9)))
        folderPreview = nil
    }

    private func setFolderPreview(page: Int, apps: [AppItem]) {
        guard case .folder(let folder) = item, let thumbs = folderThumbnails else { return }
        let prev = folderPreview ?? (0, Array(folder.apps.prefix(9)))
        guard prev.page != page || prev.apps != apps else { return }
        folderPreview = (page, apps)
        guard renderedPointSize > 0 else { return }
        let img = folderThumbnailImage(apps: apps, pointSize: renderedPointSize, scale: renderedScale)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let t = CATransition()
            t.type = prev.page == page ? .fade : .push
            t.subtype = page >= prev.page ? .fromRight : .fromLeft
            t.duration = 0.22; t.timingFunction = CAMediaTimingFunction(name: .easeOut)
            thumbs.layer?.add(t, forKey: "folderPreview")
        }
        thumbs.setImage(img, scale: renderedScale)
    }

    func refreshIndicators() {
        let store = LayoutStore.shared, prefs = store.preferences
        var badge: String?, isNew = false
        switch item {
        case .app(let app):
            isNew = store.isNewApp(app)
            let running = BadgeMonitor.shared.isRunning(app)
            runningDot.isHidden = !(prefs.showRunningIndicator && running)
            if prefs.showNotificationBadges && running { badge = BadgeMonitor.shared.badgeText(for: app) }
        case .folder(let folder):
            runningDot.isHidden = true
            if prefs.showNotificationBadges {
                let labels = folder.apps.compactMap { BadgeMonitor.shared.isRunning($0) ? BadgeMonitor.shared.badgeText(for: $0) : nil }
                if labels.count <= 1 { badge = labels.first }
                else {
                    var total = 0, numeric = true
                    for l in labels { if let n = Int(l), n >= 0 { total = min(100, total + min(100, n)) } else { numeric = false; break } }
                    badge = numeric ? (total > 99 ? "99+" : String(total)) : "•"
                }
            }
        }
        if newAppDot.isHidden != !isNew { newAppDot.isHidden = !isNew; needsLayout = true }
        setAccessibilityLabel(isNew ? String(format: L("%@, New app", "%@，新应用"), item.title) : item.title)
        if let badge {
            if badgeView.isHidden || badgeLabel.stringValue != badge { needsLayout = true }
            badgeLabel.stringValue = badge
        }
        badgeView.isHidden = badge == nil
    }

    func refreshLiveClockIfNeeded() {
        let prefs = LayoutStore.shared.preferences
        guard prefs.showLiveIcons, renderedPointSize > 0, renderedStyle == prefs.iconStyle else { return }
        let hasClock: Bool
        switch item {
        case .app(let a): hasClock = a.bundleIdentifier == "com.apple.clock"
        case .folder(let f): hasClock = (folderPreview?.apps ?? Array(f.apps.prefix(9))).contains { $0.bundleIdentifier == "com.apple.clock" }
        }
        if hasClock { renderIcon(pointSize: renderedPointSize, scale: renderedScale) }
    }

    func setPressed(_ pressed: Bool) {
        guard pressed != iconImageView.isPressed else { return }
        iconImageView.isPressed = pressed; folderThumbnails?.isPressed = pressed
        let nc = NotificationCenter.default
        if pressed, let window { nc.addObserver(self, selector: #selector(cancelPressOnResignKey), name: NSWindow.didResignKeyNotification, object: window) }
        else { nc.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil) }
    }

    @objc private func cancelPressOnResignKey(_ n: Notification) { setPressed(false) }

    private func updateFolderTargetState() {
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, dur: TimeInterval = reduce ? 0 : 0.16
        NSAnimationContext.runAnimationGroup { $0.duration = dur; folderTargetHalo.animator().alphaValue = isFolderDropTarget ? 1 : 0 }
        if let l = folderTargetHalo.layer, !reduce {
            let cur = l.presentation()?.transform ?? l.transform, s: CGFloat = isFolderDropTarget ? 1 : 0.92
            var target = CATransform3DTranslate(CATransform3DIdentity, l.bounds.midX, l.bounds.midY, 0)
            target = CATransform3DScale(target, s, s, 1)
            target = CATransform3DTranslate(target, -l.bounds.midX, -l.bounds.midY, 0)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            l.transform = target
            let anim = CABasicAnimation(keyPath: "transform")
            anim.fromValue = NSValue(caTransform3D: cur); anim.toValue = NSValue(caTransform3D: target)
            anim.duration = dur; anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            l.add(anim, forKey: "haloScale"); CATransaction.commit()
        }
    }

    func makeDragImage() -> NSImage {
        if case .folder(let folder) = item {
            let prefs = LayoutStore.shared.preferences
            return IconRenderer.shared.folderIcon(for: folder, style: prefs.iconStyle, liveEnabled: prefs.showLiveIcons,
                                                  pointSize: max(1, renderedPointSize), scale: max(1, renderedScale))
        }
        return iconImageView.makeNSImage(pointSize: iconSize)
    }
}

private final class TileIconView: NSView {
    private let artworkLayer = CALayer()
    private var bitmap: CGImage?
    private var pressedBitmap: CGImage?
    var isPressed = false {
        didSet {
            if !isPressed { pressedBitmap = nil }
            updateContents(scale: artworkLayer.contentsScale)
        }
    }

    override init(frame: NSRect) { super.init(frame: frame); layer = artworkLayer; wantsLayer = true }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setImage(_ image: NSImage, scale: CGFloat) {
        bitmap = (image.representations.first as? NSBitmapImageRep)?.cgImage ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        pressedBitmap = nil
        updateContents(scale: scale)
    }

    func makeNSImage(pointSize: CGFloat) -> NSImage {
        let size = NSSize(width: pointSize, height: pointSize)
        guard let bitmap else { return NSImage(size: size) }
        let rep = NSBitmapImageRep(cgImage: bitmap); rep.size = size
        let img = NSImage(size: size); img.addRepresentation(rep); return img
    }

    private func updateContents(scale: CGFloat) {
        if isPressed, pressedBitmap == nil, let bitmap { pressedBitmap = darkenedBitmap(bitmap) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        artworkLayer.contentsScale = scale
        artworkLayer.contents = isPressed ? (pressedBitmap ?? bitmap) : bitmap
        CATransaction.commit()
    }

    private func darkenedBitmap(_ b: CGImage) -> CGImage? {
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: b.width, height: b.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: b.width, height: b.height)
        ctx.setBlendMode(.copy); ctx.draw(b, in: r)
        ctx.setBlendMode(.sourceAtop); ctx.setFillColor(gray: 0, alpha: 0.60); ctx.fill(r)
        return ctx.makeImage()
    }
}

/// Layer-contents-backed text view immune to AppKit's frame-based `visibleRect` culling on off-origin pages.
final class TileTextView: NSView {
    private struct RenderKey: Equatable { let text, fontName: String; let fontSize: CGFloat; let width, height: Int; let scale: CGFloat }
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    private let textLayer = CALayer()
    private var lastKey: RenderKey?

    var stringValue = "" { didSet { if oldValue != stringValue { lastKey = nil } } }
    var font: NSFont = NSFont.systemFont(ofSize: 12.5, weight: .medium) { didSet { if oldValue != font { lastKey = nil } } }
    var textColor: NSColor = .white { didSet { lastKey = nil } }
    var alignment: NSTextAlignment = .center { didSet { if oldValue != alignment { lastKey = nil } } }
    var lineBreakMode: NSLineBreakMode = .byTruncatingTail { didSet { if oldValue != lineBreakMode { lastKey = nil } } }
    var intrinsicTextSize: NSSize { stringValue.isEmpty ? .zero : (stringValue as NSString).size(withAttributes: [.font: font]) }

    override init(frame: NSRect) {
        super.init(frame: frame); layer = textLayer; wantsLayer = true
        textLayer.masksToBounds = false; textLayer.contentsGravity = .resize
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func renderIfNeeded(scale: CGFloat) {
        let s = max(1, scale), w = bounds.width, h = bounds.height
        guard !stringValue.isEmpty, w >= 1, h >= 1 else {
            if lastKey != nil || textLayer.contents != nil {
                lastKey = nil; CATransaction.begin(); CATransaction.setDisableActions(true); textLayer.contents = nil; CATransaction.commit()
            }
            return
        }
        let pw = max(1, Int(round(w * s))), ph = max(1, Int(round(h * s)))
        let key = RenderKey(text: stringValue, fontName: font.fontName, fontSize: font.pointSize, width: pw, height: ph, scale: s)
        guard key != lastKey,
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: Self.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        lastKey = key
        ctx.scaleBy(x: s, y: s); ctx.setAllowsAntialiasing(true); ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true); ctx.setShouldSmoothFonts(false)
        let para = NSMutableParagraphStyle(); para.alignment = alignment; para.lineBreakMode = lineBreakMode
        let attr = NSAttributedString(string: stringValue, attributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: para])
        let dh = min(h, max(ceil(attr.size().height), ceil(font.ascender - font.descender + font.leading)))
        let prev = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        attr.draw(with: NSRect(x: 0, y: floor((h - dh) / 2), width: w, height: dh), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        NSGraphicsContext.current = prev
        CATransaction.begin(); CATransaction.setDisableActions(true)
        textLayer.contentsScale = s; textLayer.contents = ctx.makeImage()
        CATransaction.commit()
    }
}
