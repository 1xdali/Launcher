import CoreGraphics
import Foundation

struct TrackpadPinchRecognizer {
    struct Contact { let id: Int32; let position: CGPoint }
    private struct Gesture { let start: TimeInterval; let positions: [Int32: CGPoint] }
    private var gesture: Gesture?
    private var requireRelease = false
    private var lastTimestamp: TimeInterval?

    mutating func update(contacts: [Contact], at timestamp: TimeInterval) -> Bool {
        guard timestamp.isFinite, lastTimestamp.map({ timestamp >= $0 }) ?? true else { return false }
        lastTimestamp = timestamp
        if contacts.isEmpty { gesture = nil; requireRelease = false; return false }
        guard !requireRelease else { return false }
        if contacts.count > 4 { return cancelUntilRelease() }
        guard contacts.count == 4 else { return gesture == nil ? false : cancelUntilRelease() }

        var positions: [Int32: CGPoint] = [:]
        for c in contacts {
            guard c.position.x.isFinite, c.position.y.isFinite, positions.updateValue(c.position, forKey: c.id) == nil else {
                return cancelUntilRelease()
            }
        }
        guard let gesture else { self.gesture = Gesture(start: timestamp, positions: positions); return false }
        let dt = timestamp - gesture.start
        guard dt <= 0.85, gesture.positions.keys.allSatisfy({ positions[$0] != nil }) else { return cancelUntilRelease() }
        guard dt >= 0.065, isInwardPinch(from: gesture.positions, to: positions) else { return false }
        requireRelease = true
        return true
    }

    private mutating func cancelUntilRelease() -> Bool { gesture = nil; requireRelease = true; return false }

    private func isInwardPinch(from start: [Int32: CGPoint], to end: [Int32: CGPoint]) -> Bool {
        let sc = center(of: start.values), ec = center(of: end.values)
        guard end.values.reduce(0, { $0 + dist($1, ec) }) <= start.values.reduce(0, { $0 + dist($1, sc) }) * 0.78 else { return false }
        for (thumbID, initThumb) in start {
            guard let endThumb = end[thumbID] else { continue }
            let fingers = start.filter { $0.key != thumbID }
            let initF = center(of: fingers.values), endF = center(of: fingers.keys.compactMap { end[$0] })
            let gap = dist(initThumb, initF), spread = fingers.values.map { dist($0, initF) }.max() ?? 0
            guard gap >= 0.19, gap >= spread * 1.3, dist(endThumb, endF) <= gap * 0.68 else { continue }
            let axis = CGPoint(x: (initF.x - initThumb.x) / gap, y: (initF.y - initThumb.y) / gap)
            let thumbAdv = proj(initThumb, endThumb, axis)
            let inward = fingers.filter { id, p in end[id].map { proj(p, $0, axis) <= -0.02 } ?? false }.count
            if (inward >= 2 && thumbAdv >= 0.035) || (inward == 3 && abs(thumbAdv) < 0.035) { return true }
        }
        return false
    }

    private func center(of pts: some Collection<CGPoint>) -> CGPoint {
        let s = pts.reduce(into: CGPoint.zero) { $0.x += $1.x; $0.y += $1.y }
        return CGPoint(x: s.x / CGFloat(pts.count), y: s.y / CGFloat(pts.count))
    }
    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    private func proj(_ a: CGPoint, _ b: CGPoint, _ axis: CGPoint) -> CGFloat { (b.x - a.x) * axis.x + (b.y - a.y) * axis.y }
}
