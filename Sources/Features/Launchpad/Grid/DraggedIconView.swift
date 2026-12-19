import AppKit
import QuartzCore

final class DraggedIconView: NSView {
    private let artwork = NSImageView()
    var image: NSImage? { artwork.image }

    init(image: NSImage, frame: NSRect, grabPoint: NSPoint, lift: Bool = true) {
        super.init(frame: frame)
        wantsLayer = true
        artwork.frame = bounds; artwork.autoresizingMask = [.width, .height]
        artwork.image = image; artwork.imageScaling = .scaleProportionallyUpOrDown; artwork.wantsLayer = true
        artwork.layer?.shadowColor = NSColor.black.cgColor; artwork.layer?.shadowOpacity = 0.36
        artwork.layer?.shadowRadius = 12; artwork.layer?.shadowOffset = CGSize(width: 0, height: -5)
        addSubview(artwork)

        if lift, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let layer = artwork.layer {
            let s: CGFloat = 1.10
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.setAffineTransform(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: (bounds.midX - grabPoint.x) * (s - 1), ty: (bounds.midY - grabPoint.y) * (s - 1)))
            let rise = CABasicAnimation(keyPath: "transform")
            rise.fromValue = NSValue(caTransform3D: CATransform3DIdentity); rise.duration = 0.14
            rise.timingFunction = CAMediaTimingFunction(name: .easeOut); layer.add(rise, forKey: "lift")
            CATransaction.commit()
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var visibleFrame: NSRect {
        let t = (artwork.layer?.presentation() ?? artwork.layer)?.affineTransform() ?? .identity
        return bounds.offsetBy(dx: -bounds.midX, dy: -bounds.midY).applying(t).offsetBy(dx: frame.midX, dy: frame.midY)
    }

    func land(in destination: NSRect?, intoFolder: Bool = false) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { removeFromSuperview(); return }
        let start = visibleFrame
        CATransaction.begin(); CATransaction.setDisableActions(true)
        artwork.layer?.removeAnimation(forKey: "lift"); artwork.layer?.setAffineTransform(.identity); frame = start
        CATransaction.commit()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.19; ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
            if let dest = destination {
                let inset = intoFolder ? dest.width * 0.34 : 0
                animator().frame = dest.insetBy(dx: inset, dy: inset)
            }
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in self?.removeFromSuperview() })
    }
}
