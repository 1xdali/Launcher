import AppKit
import QuartzCore

final class PageMotion {
    struct Destination { var page: Int; var velocity: CGFloat = 0; var position: CGFloat? = nil }

    private let track: NSView
    private var isFingerSwiping = false
    private var swipeBaseTx: CGFloat = 0, swipeOffsetX: CGFloat = 0, swipeVelocityX: CGFloat = 0
    private var swipeSampleTime: TimeInterval?
    private var pendingSwipeDelta = NSPoint.zero
    private var rejectedSwipe = false
    private var discreteScrollCooldown: TimeInterval = -.infinity

    init(track: NSView) { self.track = track }

    var offset: CGFloat {
        guard let layer = track.layer else { return 0 }
        return isFingerSwiping ? layer.transform.m41 : (layer.presentation()?.transform.m41 ?? layer.transform.m41)
    }

    func move(to target: CGFloat, animated: Bool, velocity: CGFloat = 0, from position: CGFloat? = nil) {
        guard let layer = track.layer else { return }
        let current = position ?? offset
        isFingerSwiping = false
        let dist = target - current

        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: "pageSnap")
        layer.transform = CATransform3DMakeTranslation(target, 0, 0)
        if animated && abs(dist) > 0.5 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let s = CASpringAnimation(keyPath: "transform.translation.x")
            s.fromValue = current; s.toValue = target; s.mass = 1; s.stiffness = 420; s.damping = 39
            s.initialVelocity = min(14, max(-14, velocity / dist)); s.duration = s.settlingDuration
            layer.add(s, forKey: "pageSnap")
        }
        CATransaction.commit()
    }

    func destination(for event: NSEvent, currentPage: Int, pageCount: Int, width: CGFloat) -> Destination? {
        guard pageCount > 1, width > 0, let layer = track.layer, event.momentumPhase.isEmpty else { return nil }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY

        if !event.hasPreciseScrollingDeltas || event.phase.isEmpty {
            guard abs(dx) > abs(dy), event.timestamp - discreteScrollCooldown > 0.20 else { return nil }
            let target = currentPage + (dx < 0 ? 1 : -1)
            guard (0..<pageCount).contains(target) else { return nil }
            discreteScrollCooldown = event.timestamp
            return Destination(page: target)
        }

        if event.phase == .began { pendingSwipeDelta = .zero; rejectedSwipe = false }
        if event.phase == .ended || event.phase == .cancelled {
            guard isFingerSwiping else { return nil }
            let pos = layer.transform.m41
            let age = event.timestamp - (swipeSampleTime ?? event.timestamp)
            let vel = event.phase == .cancelled ? 0 : swipeVelocityX * max(0, 1 - age / 0.12)
            let rel = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? swipeBaseTx + swipeOffsetX : pos
            let travel = -(rel + vel * 0.21) / width - CGFloat(currentPage)
            let target = (event.phase == .cancelled || abs(travel) < 0.27) ? currentPage : currentPage + (travel < 0 ? -1 : 1) * max(1, Int(abs(travel).rounded()))
            return Destination(page: target, velocity: vel, position: pos)
        }
        guard !rejectedSwipe, event.phase == .began || event.phase == .changed else { return nil }

        var delta = dx
        if !isFingerSwiping {
            pendingSwipeDelta.x += dx; pendingSwipeDelta.y += dy
            guard hypot(pendingSwipeDelta.x, pendingSwipeDelta.y) >= 5 else { return nil }
            guard abs(pendingSwipeDelta.x) >= abs(pendingSwipeDelta.y) * 0.85 else { rejectedSwipe = true; return nil }
            swipeBaseTx = offset; swipeOffsetX = 0; swipeVelocityX = 0; swipeSampleTime = nil
            isFingerSwiping = true; delta = pendingSwipeDelta.x; layer.removeAnimation(forKey: "pageSnap")
        }

        swipeOffsetX += delta
        let dt = min(0.08, max(0.004, event.timestamp - (swipeSampleTime ?? event.timestamp - 1.0 / 60)))
        swipeSampleTime = event.timestamp
        let vel = min(width * 4, max(-width * 4, delta / dt))
        swipeVelocityX += (vel - swipeVelocityX) * (1 - exp(-dt / 0.035))

        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return nil }
        let raw = swipeBaseTx + swipeOffsetX
        let edge = min(0, max(-CGFloat(pageCount - 1) * width, raw)), excess = raw - edge
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.transform = CATransform3DMakeTranslation(edge + (excess * 0.45) / (1 + abs(excess) / width), 0, 0)
        CATransaction.commit()
        return nil
    }
}
