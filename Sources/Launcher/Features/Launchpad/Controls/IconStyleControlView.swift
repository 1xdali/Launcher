import AppKit

class LauncherToolbarButton: NSButton {
    override init(frame: NSRect) {
        super.init(frame: frame)
        imagePosition = .imageOnly; isBordered = false; contentTintColor = .white; focusRingType = .exterior
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayOptionsChanged),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { NSWorkspace.shared.notificationCenter.removeObserver(self) }

    override var canBecomeKeyView: Bool { acceptsFirstResponder && isEnabled && !isHiddenOrHasHiddenAncestor }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 4, dy: 4) }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: focusRingMaskBounds).fill() }
    override func accessibilityPerformPress() -> Bool { guard isEnabled, !isHiddenOrHasHiddenAncestor else { return false }; performClick(nil); return true }

    override func draw(_ dirtyRect: NSRect) {
        let ws = NSWorkspace.shared, hc = ws.accessibilityDisplayShouldIncreaseContrast
        let opaque = hc || ws.accessibilityDisplayShouldReduceTransparency
        (opaque ? NSColor(white: isHighlighted ? 0.28 : 0.13, alpha: 1) : NSColor(white: 1, alpha: isHighlighted ? 0.28 : 0.16)).setFill()
        NSBezierPath(ovalIn: focusRingMaskBounds).fill()
        NSColor(white: 1, alpha: hc ? 1 : 0.34).setStroke()
        let lw: CGFloat = hc ? 1.5 : 0.9
        let border = NSBezierPath(ovalIn: focusRingMaskBounds.insetBy(dx: lw / 2, dy: lw / 2))
        border.lineWidth = lw; border.stroke()
        super.draw(dirtyRect)
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty, event.keyCode == 36 || event.keyCode == 76 { performClick(nil) }
        else { super.keyDown(with: event) }
    }
    @objc private func displayOptionsChanged() { needsDisplay = true }
}

final class LauncherSettingsButton: LauncherToolbarButton {
    override init(frame: NSRect) {
        super.init(frame: frame)
        image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshLocalizedText() {
        toolTip = L("Settings (⌘,)", "设置（⌘,）")
        setAccessibilityLabel(L("Settings", "设置"))
        setAccessibilityHelp(L("Opens Launcher settings.", "打开 Launcher 设置。"))
    }
}

final class LauncherIconStyleControl: LauncherToolbarButton {
    var onSelectStyle: ((IconStyle) -> Void)?
    private var selectedStyle: IconStyle = .standard

    override init(frame: NSRect) {
        super.init(frame: frame)
        target = self; action = #selector(cycleStyle)
        refresh(selectedStyle: LayoutStore.shared.preferences.iconStyle)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var nextStyle: IconStyle { selectedStyle == .standard ? .clear : .standard }

    func refresh(selectedStyle: IconStyle) {
        self.selectedStyle = selectedStyle
        image = Self.symbol(for: selectedStyle, size: 15)
        let cur = selectedStyle.displayName, next = nextStyle.displayName
        setAccessibilityLabel(L("Icon style", "图标样式")); setAccessibilityValue(cur)
        setAccessibilityHelp(L("Switches to \(next).", "切换为\(next)。"))
        toolTip = L("Icon style: \(cur). Click for \(next).", "图标样式：\(cur)。点击切换为\(next)。")
    }

    static func symbol(for style: IconStyle, size: CGFloat) -> NSImage? {
        let name = style == .standard ? "square.grid.2x2" : "square.on.square"
        return (NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage(systemSymbolName: "drop.fill", accessibilityDescription: nil))?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
    }

    @objc private func cycleStyle() { let next = nextStyle; refresh(selectedStyle: next); onSelectStyle?(next) }
}
