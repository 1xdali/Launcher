import AppKit
import QuartzCore

final class LauncherWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private let backdropView = LauncherBackdropView()
    private let dimLayer = NSView()
    let containerView = NSView()
    var onScrollWheel: ((NSEvent) -> Bool)?
    private(set) var activeScreen: NSScreen?
    private var transitionID = 0

    init() {
        let initial = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        super.init(contentRect: initial, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true; backgroundColor = .clear; isOpaque = false; hasShadow = false
        hidesOnDeactivate = false; acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let root = NSView(frame: initial); root.wantsLayer = true; contentView = root
        for v in [backdropView, dimLayer, containerView] {
            v.wantsLayer = true; v.autoresizingMask = [.width, .height]; v.frame = root.bounds; root.addSubview(v)
        }
        applyAppearancePreferences()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, onScrollWheel?(event) == true { return }
        super.sendEvent(event)
    }

    func applyAppearancePreferences() {
        let prefs = LayoutStore.shared.preferences
        title = L("Launchpad", "启动台")
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        level = NSWindow.Level(rawValue: prefs.showDock ? (dockLevel - 1) : (dockLevel + 1))
        CATransaction.begin(); CATransaction.setAnimationDuration(0.2)
        dimLayer.layer?.backgroundColor = NSColor(white: 0, alpha: prefs.dimBackground ? 0.38 : 0.04).cgColor
        CATransaction.commit()
    }

    var dockBottomInset: CGFloat {
        guard LayoutStore.shared.preferences.showDock, let screen = activeScreen ?? NSScreen.main else { return 0 }
        let h = max(0, screen.visibleFrame.minY - screen.frame.minY)
        return h > 10 ? h + 8 : 0
    }

    private func centeredScaleTransform(_ scale: CGFloat) -> CATransform3D {
        let cx = containerView.bounds.midX, cy = containerView.bounds.midY
        return CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(cx, cy, 0), scale, scale, 1), -cx, -cy, 0)
    }

    func prepareOnPreferredScreen() {
        title = L("Launchpad", "启动台")
        let ptr = NSEvent.mouseLocation
        activeScreen = LayoutStore.shared.preferences.openOnScreen == .screenWithPointer
            ? (NSScreen.screens.first { NSMouseInRect(ptr, $0.frame, false) } ?? NSScreen.main)
            : (NSScreen.main ?? NSScreen.screens.first)
        if let screen = activeScreen, frame != screen.frame { setFrame(screen.frame, display: false) }
        refreshBackground()
    }

    func refreshBackground() { backdropView.refresh(for: activeScreen) }

    func presentAnimated() {
        animatePresentation(showing: true); ignoresMouseEvents = false
        NSApp.activate(ignoringOtherApps: true); makeKeyAndOrderFront(nil)
    }

    func dismissAnimated() { ignoresMouseEvents = true; animatePresentation(showing: false) }

    func dismissImmediately() {
        transitionID += 1
        ignoresMouseEvents = true
        contentView?.layer?.removeAnimation(forKey: "visibility")
        containerView.layer?.removeAnimation(forKey: "visibility")
        CATransaction.begin(); CATransaction.setDisableActions(true)
        contentView?.layer?.opacity = 0
        CATransaction.commit()
        orderOut(nil)
    }

    private func animatePresentation(showing: Bool) {
        transitionID += 1
        let id = transitionID
        guard let root = contentView?.layer, let grid = containerView.layer else { if !showing { orderOut(nil) }; return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let resting = reduce ? CATransform3DIdentity : centeredScaleTransform(1.04)
        let startOp = isVisible ? root.presentation()?.opacity ?? root.opacity : 0
        let startT = isVisible ? grid.presentation()?.transform ?? grid.transform : resting
        let endOp: Float = showing ? 1 : 0, endT = showing ? CATransform3DIdentity : resting
        let dur = reduce ? 0.10 : (showing ? 0.19 : 0.15)
        let timing = CAMediaTimingFunction(name: showing ? .easeOut : .easeInEaseOut)

        CATransaction.begin(); CATransaction.setDisableActions(true)
        if !showing { CATransaction.setCompletionBlock { [weak self] in if self?.transitionID == id { self?.orderOut(nil) } } }
        let op = CABasicAnimation(keyPath: "opacity")
        op.fromValue = startOp; op.toValue = endOp; op.duration = dur; op.timingFunction = timing
        root.opacity = endOp; root.add(op, forKey: "visibility")
        grid.transform = endT; grid.removeAnimation(forKey: "visibility")
        if !reduce {
            let t = CABasicAnimation(keyPath: "transform")
            t.fromValue = NSValue(caTransform3D: startT); t.toValue = NSValue(caTransform3D: endT)
            t.duration = dur; t.timingFunction = timing; grid.add(t, forKey: "visibility")
        }
        CATransaction.commit()
    }
}
