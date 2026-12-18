import AppKit
import QuartzCore

final class LaunchpadLivePreviewView: NSView {
    private struct RenderSignature: Equatable {
        var iconStyle: IconStyle, showLiveIcons: Bool, items: [GridItem], backingScale: CGFloat, reduceTransparency: Bool
    }

    private final class PreviewTileView: NSView {
        let iconView = NSImageView()
        let badgeView = NSView()
        let badgeLabel = NSTextField(labelWithString: "")
        let titleLabel = NSTextField(labelWithString: "")
        let runningDot = NSView()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            iconView.imageScaling = .scaleProportionallyUpOrDown
            addSubview(iconView)

            badgeView.wantsLayer = true; badgeView.layer?.backgroundColor = NSColor.systemRed.cgColor; badgeView.isHidden = true
            badgeLabel.textColor = .white; badgeLabel.alignment = .center
            badgeView.addSubview(badgeLabel); addSubview(badgeView)

            titleLabel.font = .systemFont(ofSize: 7.0, weight: .medium)
            titleLabel.textColor = NSColor(white: 1, alpha: 0.95)
            titleLabel.alignment = .center; titleLabel.lineBreakMode = .byTruncatingTail; titleLabel.maximumNumberOfLines = 1
            titleLabel.wantsLayer = true
            titleLabel.layer?.shadowColor = NSColor.black.cgColor; titleLabel.layer?.shadowOpacity = 0.65
            titleLabel.layer?.shadowRadius = 1.5; titleLabel.layer?.shadowOffset = CGSize(width: 0, height: -0.5)
            addSubview(titleLabel)

            runningDot.wantsLayer = true; runningDot.layer?.backgroundColor = NSColor(white: 1, alpha: 0.92).cgColor
            runningDot.isHidden = true; addSubview(runningDot)
        }
        required init?(coder: NSCoder) { fatalError() }

        func layoutContents(showNames: Bool) {
            let w = bounds.width, h = bounds.height
            guard w > 4, h > 4 else { return }
            let canShowName = showNames && h >= 17.5
            titleLabel.isHidden = !canShowName
            let showDot = !runningDot.isHidden, dotSize: CGFloat = h < 22 ? 2.5 : 3.0, dotGap: CGFloat = showDot ? 1.5 : 0
            let labelH: CGFloat, gap: CGFloat
            if canShowName {
                let fs = max(5.5, min(7.5, floor((h * 0.235) * 2) / 2))
                if titleLabel.font?.pointSize != fs { titleLabel.font = .systemFont(ofSize: fs, weight: .medium) }
                labelH = ceil(fs + 2.5); gap = 0.5
            } else { labelH = 0; gap = 0 }

            let bottomH = (showDot ? dotSize + dotGap : 0) + labelH + gap
            let side = floor(min(max(8, w * 0.72), max(8, h - bottomH - 1.5)))
            let base = floor((h - (side + bottomH)) / 2)
            let labelY = base + (showDot ? dotSize + dotGap : 0)
            let iconRect = NSRect(x: floor((w - side) / 2), y: labelY + labelH + gap, width: side, height: side)
            iconView.frame = iconRect

            let bSize = max(6, min(10, round(side * 0.36))), pad = side * 0.095
            badgeView.layer?.cornerRadius = bSize / 2
            badgeView.frame = NSRect(x: iconRect.maxX - pad - bSize * 0.65, y: iconRect.maxY - pad - bSize * 0.65, width: bSize, height: bSize)
            let bfs = max(4.5, round(bSize * 0.62))
            if badgeLabel.font?.pointSize != bfs { badgeLabel.font = .systemFont(ofSize: bfs, weight: .bold) }
            let bth = ceil(badgeLabel.intrinsicContentSize.height)
            badgeLabel.frame = NSRect(x: 0, y: floor((bSize - bth) / 2), width: bSize, height: bth)

            if canShowName { titleLabel.frame = NSRect(x: 1, y: floor(labelY), width: max(1, w - 2), height: labelH) }
            runningDot.layer?.cornerRadius = dotSize / 2
            runningDot.frame = NSRect(x: floor((w - dotSize) / 2), y: floor(max(0, base)), width: dotSize, height: dotSize)
        }
    }

    private let backdropView = LauncherBackdropView()
    private let dimView = NSView()
    private let hotCornerGlow = CAGradientLayer()
    private let menuBarView = NSView(), menuAppleDot = NSImageView(), menuAppTitle = NSTextField(labelWithString: "Finder")
    private let menuLauncherIcon = NSImageView(), menuWifiIcon = NSImageView(), menuClockLabel = NSTextField(labelWithString: "9:41")
    private let searchPill = NSView(), searchGlyph = NSImageView(), searchPlaceholder = NSTextField(labelWithString: "")
    private let styleGlyph = NSImageView(), settingsGlyph = NSImageView()
    private var displayedStyle: IconStyle?
    private let iconsContainer = NSView()
    private var tilePool: [PreviewTileView] = []
    private var activeTileCount = 0
    private let pageDotsContainer = NSView()
    private let dockPill = NSView(), dockLauncherIcon = NSImageView(), dockDivider = NSView()
    private var dockCompanionIcons: [NSImageView] = []

    private let renderQueue: OperationQueue = {
        let q = OperationQueue(); q.name = "com.launcher.settings.previewRender"; q.qualityOfService = .userInitiated; q.maxConcurrentOperationCount = 1; return q
    }()
    private var lastRenderSignature: RenderSignature?
    private var activeRender: BlockOperation?
    private struct DockArtwork: Equatable {
        let style: DockIconStyle
        let dark: Bool
        let companions: [AppItem]
        let scale: CGFloat
    }
    private var requestedDockArtwork: DockArtwork?
    private var dockRender: BlockOperation?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true; layer?.cornerRadius = 2; layer?.masksToBounds = true
        if #available(macOS 14.0, *) { clipsToBounds = true }

        addSubview(backdropView)
        dimView.wantsLayer = true; addSubview(dimView)

        hotCornerGlow.type = .radial; hotCornerGlow.startPoint = CGPoint(x: 0.5, y: 0.5); hotCornerGlow.endPoint = CGPoint(x: 1, y: 1)
        hotCornerGlow.isHidden = true; layer?.addSublayer(hotCornerGlow)

        menuBarView.wantsLayer = true; menuBarView.layer?.backgroundColor = NSColor(white: 0, alpha: 0.24).cgColor
        addSubview(menuBarView)
        func sym(_ n: String, _ pt: CGFloat, _ w: NSFont.Weight, _ a: CGFloat) -> NSImage? {
            NSImage(systemSymbolName: n, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: pt, weight: w))
        }
        menuAppleDot.image = sym("apple.logo", 8.5, .semibold, 0.9); menuAppleDot.contentTintColor = NSColor(white: 1, alpha: 0.9)
        menuAppTitle.font = .systemFont(ofSize: 8.5, weight: .semibold); menuAppTitle.textColor = NSColor(white: 1, alpha: 0.88)
        menuLauncherIcon.image = sym("square.grid.3x3.fill", 8, .semibold, 0.92); menuLauncherIcon.contentTintColor = NSColor(white: 1, alpha: 0.92)
        menuWifiIcon.image = sym("wifi", 8, .medium, 0.85); menuWifiIcon.contentTintColor = NSColor(white: 1, alpha: 0.85)
        menuClockLabel.font = .monospacedDigitSystemFont(ofSize: 8.5, weight: .medium); menuClockLabel.textColor = NSColor(white: 1, alpha: 0.88); menuClockLabel.alignment = .right
        [menuAppleDot, menuAppTitle, menuLauncherIcon, menuWifiIcon, menuClockLabel].forEach { menuBarView.addSubview($0) }

        searchPill.wantsLayer = true; searchPill.layer?.cornerRadius = 8; searchPill.layer?.cornerCurve = .continuous
        searchPill.layer?.backgroundColor = NSColor(white: 1, alpha: 0.16).cgColor
        searchPill.layer?.borderWidth = 0.5; searchPill.layer?.borderColor = NSColor(white: 1, alpha: 0.28).cgColor
        addSubview(searchPill)
        searchGlyph.image = sym("magnifyingglass", 8, .semibold, 0.78); searchGlyph.contentTintColor = NSColor(white: 1, alpha: 0.78)
        searchPlaceholder.font = .systemFont(ofSize: 8.5, weight: .medium); searchPlaceholder.textColor = NSColor(white: 1, alpha: 0.68)
        searchPill.addSubview(searchGlyph); searchPill.addSubview(searchPlaceholder)

        for g in [styleGlyph, settingsGlyph] {
            g.wantsLayer = true; g.layer?.cornerRadius = 8.5
            g.layer?.backgroundColor = NSColor(white: 1, alpha: 0.16).cgColor
            g.layer?.borderWidth = 0.5; g.layer?.borderColor = NSColor(white: 1, alpha: 0.28).cgColor
            g.contentTintColor = .white; g.imageScaling = .scaleNone; addSubview(g)
        }
        settingsGlyph.image = sym("gearshape", 8, .medium, 1)
        addSubview(iconsContainer)

        pageDotsContainer.wantsLayer = true
        for i in 0..<3 {
            let dot = NSView(frame: NSRect(x: CGFloat(i) * 9, y: 0, width: 4.5, height: 4.5))
            dot.wantsLayer = true; dot.layer?.cornerRadius = 2.25
            dot.layer?.backgroundColor = NSColor(white: 1, alpha: i == 0 ? 0.94 : 0.34).cgColor
            pageDotsContainer.addSubview(dot)
        }
        addSubview(pageDotsContainer)

        dockPill.wantsLayer = true; dockPill.layer?.cornerRadius = 9; dockPill.layer?.cornerCurve = .continuous
        dockPill.layer?.backgroundColor = NSColor(white: 1, alpha: 0.20).cgColor
        dockPill.layer?.borderWidth = 0.5; dockPill.layer?.borderColor = NSColor(white: 1, alpha: 0.34).cgColor
        addSubview(dockPill)
        dockLauncherIcon.imageScaling = .scaleProportionallyUpOrDown; dockPill.addSubview(dockLauncherIcon)
        dockDivider.wantsLayer = true; dockDivider.layer?.backgroundColor = NSColor(white: 1, alpha: 0.28).cgColor; dockPill.addSubview(dockDivider)
        for _ in 0..<5 { let iv = NSImageView(); iv.imageScaling = .scaleProportionallyUpOrDown; dockPill.addSubview(iv); dockCompanionIcons.append(iv) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        let dark = SettingsDesign.isDark(effectiveAppearance)
        layer?.borderColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.14 : 0.12).cgColor
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        guard w > 20, h > 20 else { return }
        backdropView.frame = bounds; dimView.frame = bounds
        CATransaction.begin(); CATransaction.setDisableActions(true); layoutHotCornerGlow(); CATransaction.commit()

        let menuH: CGFloat = 18
        menuBarView.frame = NSRect(x: 0, y: h - menuH, width: w, height: menuH)
        menuAppleDot.frame = NSRect(x: 10, y: 4, width: 10, height: 10)
        menuAppTitle.frame = NSRect(x: 24, y: 3.5, width: 52, height: 11)
        menuClockLabel.frame = NSRect(x: w - 38, y: 3.5, width: 28, height: 11)
        menuWifiIcon.frame = NSRect(x: menuClockLabel.frame.minX - 15, y: 4, width: 11, height: 10)
        menuLauncherIcon.frame = NSRect(x: menuWifiIcon.frame.minX - 15, y: 4, width: 10, height: 10)

        let sw = min(148, w * 0.34)
        searchPill.frame = NSRect(x: floor((w - sw) / 2), y: h - menuH - 25, width: sw, height: 17)
        searchGlyph.frame = NSRect(x: 8, y: 3.5, width: 10, height: 10)
        searchPlaceholder.frame = NSRect(x: 22, y: 3, width: sw - 28, height: 11)
        styleGlyph.frame = NSRect(x: searchPill.frame.minX - 23, y: searchPill.frame.minY, width: 17, height: 17)
        settingsGlyph.frame = NSRect(x: searchPill.frame.maxX + 6, y: searchPill.frame.minY, width: 17, height: 17)

        layoutDockPill()
        let dockH: CGFloat = dockPill.isHidden ? 0 : 28
        pageDotsContainer.frame = NSRect(x: floor(w / 2 - 11.25), y: dockPill.isHidden ? 7 : 34, width: 22.5, height: 4.5)
        let bottomSpace: CGFloat = dockPill.isHidden ? 16 : (dockH + 14), topSpace: CGFloat = menuH + 28
        let sidePad = max(18, floor(w * 0.055))
        iconsContainer.frame = NSRect(x: sidePad, y: bottomSpace, width: w - sidePad * 2, height: max(40, h - bottomSpace - topSpace))
        layoutMiniIcons()
    }

    private func layoutDockPill() {
        let keep = LayoutStore.shared.preferences.keepInDock, sz: CGFloat = 17, gap: CGFloat = 6, padX: CGFloat = 8
        let pillW = padX * 2 + (keep ? sz + 10 : 0) + CGFloat(dockCompanionIcons.count) * sz + CGFloat(max(0, dockCompanionIcons.count - 1)) * gap
        dockPill.frame = NSRect(x: floor((bounds.width - pillW) / 2), y: 8, width: pillW, height: 24)
        var x = padX; let y = floor((24 - sz) / 2)
        dockLauncherIcon.isHidden = !keep; dockDivider.isHidden = !keep
        if keep {
            dockLauncherIcon.frame = NSRect(x: x, y: y - 0.5, width: sz + 1, height: sz + 1); x += sz + 5
            dockDivider.frame = NSRect(x: x, y: 5, width: 0.75, height: 14); x += 5
        }
        for iv in dockCompanionIcons { iv.frame = NSRect(x: x, y: y, width: sz, height: sz); x += sz + gap }
    }

    private func layoutHotCornerGlow() {
        let c = LayoutStore.shared.preferences.hotCorner
        guard c != .off else { hotCornerGlow.isHidden = true; return }
        hotCornerGlow.isHidden = false
        let s: CGFloat = 84, a = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        hotCornerGlow.colors = [a.withAlphaComponent(0.75).cgColor, a.withAlphaComponent(0.20).cgColor, a.withAlphaComponent(0).cgColor]
        let x: CGFloat = (c == .topRight || c == .bottomRight) ? bounds.width - s / 2 : -s / 2
        let y: CGFloat = (c == .topLeft || c == .topRight) ? bounds.height - s / 2 : -s / 2
        hotCornerGlow.frame = CGRect(x: x, y: y, width: s, height: s)
    }

    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); refreshPreview() }

    func refreshBackground() { backdropView.refresh() }

    func refreshPreview(forceIcons: Bool = false) {
        let prefs = LayoutStore.shared.preferences
        searchPlaceholder.stringValue = L("Search Apps", "搜索应用")
        if displayedStyle != prefs.iconStyle {
            displayedStyle = prefs.iconStyle
            styleGlyph.image = LauncherIconStyleControl.symbol(for: prefs.iconStyle, size: 8)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        dimView.layer?.backgroundColor = NSColor(white: 0, alpha: prefs.dimBackground ? 0.38 : 0.04).cgColor
        dockPill.isHidden = !prefs.showDock
        menuLauncherIcon.isHidden = prefs.hideMenuBarIcon
        refreshBackground()

        let items = Array(LayoutStore.shared.layout.pages.first?.items.prefix(prefs.pageCapacity) ?? [])
        while tilePool.count < items.count {
            let t = PreviewTileView(); t.isHidden = true; iconsContainer.addSubview(t); tilePool.append(t)
        }
        let scale = window?.backingScaleFactor ?? 2
        activeTileCount = items.count
        let anyBadge = items.contains { if case .app(let a) = $0 { return BadgeMonitor.shared.badgeText(for: a) != nil }; return false }
        let anyRun = items.contains { if case .app(let a) = $0 { return BadgeMonitor.shared.isRunning(a) }; return false }

        for (i, tile) in tilePool.enumerated() {
            guard i < items.count else { tile.isHidden = true; continue }
            let item = items[i]; tile.isHidden = false
            if lastRenderSignature?.items.indices.contains(i) != true || lastRenderSignature?.items[i] != item {
                tile.iconView.image = nil
            }
            tile.titleLabel.stringValue = item.title; tile.titleLabel.isHidden = !prefs.showAppNames
            if prefs.showNotificationBadges {
                var b: String?; if case .app(let a) = item { b = BadgeMonitor.shared.badgeText(for: a) }
                if !anyBadge && (i == 1 || i == 5) { b = i == 1 ? "3" : "1" }
                tile.badgeView.isHidden = b == nil; if let b { tile.badgeLabel.stringValue = b }
            } else { tile.badgeView.isHidden = true }
            if prefs.showRunningIndicator {
                var r = false; if case .app(let a) = item { r = BadgeMonitor.shared.isRunning(a) }
                if !anyRun && (i == 0 || i == 2 || i == 4) { r = true }
                tile.runningDot.isHidden = !r
            } else { tile.runningDot.isHidden = true }
        }

        let sig = RenderSignature(iconStyle: prefs.iconStyle, showLiveIcons: prefs.showLiveIcons, items: items, backingScale: scale,
                                  reduceTransparency: prefs.iconStyle == .clear && NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        if forceIcons || sig != lastRenderSignature { lastRenderSignature = sig; renderIcons(for: sig) }

        let apps = Array(LayoutStore.shared.allInstalledApps.prefix(dockCompanionIcons.count))
        let dockArtwork = DockArtwork(style: prefs.dockIconStyle, dark: prefs.alwaysUseDarkDockVariant,
                                      companions: apps, scale: scale)
        if forceIcons || requestedDockArtwork != dockArtwork {
            requestedDockArtwork = dockArtwork
            renderDockArtwork(dockArtwork)
        }
        needsLayout = true
    }

    private func renderDockArtwork(_ request: DockArtwork) {
        dockRender?.cancel()
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak self, weak operation] in
            guard let operation, !operation.isCancelled else { return }
            let renderer = IconRenderer.shared
            let launcher = renderer.renderDockIcon(style: request.style, darkVariant: request.dark, size: 32)
            let companions = request.companions.map {
                renderer.icon(for: $0, style: .standard, liveEnabled: false, pointSize: 20, scale: request.scale)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.dockRender === operation else { return }
                self.dockRender = nil
                self.dockLauncherIcon.image = launcher
                for (index, view) in self.dockCompanionIcons.enumerated() {
                    view.image = companions.indices.contains(index) ? companions[index] : nil
                }
            }
        }
        dockRender = operation
        renderQueue.addOperation(operation)
    }

    private func renderIcons(for sig: RenderSignature) {
        activeRender?.cancel(); activeRender = nil
        let op = BlockOperation()
        op.addExecutionBlock { [weak op, weak self] in
            guard let op else { return }
            var imgs: [NSImage] = []; imgs.reserveCapacity(sig.items.count)
            for item in sig.items {
                guard !op.isCancelled else { return }
                switch item {
                case .app(let a): imgs.append(IconRenderer.shared.icon(for: a, style: sig.iconStyle, liveEnabled: sig.showLiveIcons, pointSize: 36, scale: sig.backingScale))
                case .folder(let f): imgs.append(IconRenderer.shared.folderIcon(for: f, style: sig.iconStyle, liveEnabled: sig.showLiveIcons, pointSize: 36, scale: sig.backingScale))
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.activeRender === op else { return }
                self.activeRender = nil
                for (t, img) in zip(self.tilePool, imgs) { t.iconView.image = img }
            }
        }
        activeRender = op; renderQueue.addOperation(op)
    }

    private func layoutMiniIcons() {
        let prefs = LayoutStore.shared.preferences, cols = prefs.clampedGridColumns, rows = prefs.clampedGridRows
        let w = iconsContainer.bounds.width, h = iconsContainer.bounds.height
        guard w > 10, h > 10 else { return }
        let cw = w / CGFloat(cols), ch = h / CGFloat(rows)
        for i in 0..<min(activeTileCount, tilePool.count) {
            let t = tilePool[i]
            t.frame = NSRect(x: CGFloat(i % cols) * cw, y: h - CGFloat(i / cols + 1) * ch, width: cw, height: ch)
            t.layoutContents(showNames: prefs.showAppNames)
        }
    }
}
