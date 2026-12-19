import AppKit
import Foundation

final class HotKeyManager {
    static let shared = HotKeyManager()
    static let globalPinchListeningDidChange = Notification.Name("Launcher.globalPinchListeningDidChange")
    static let disableSystemGestureCommand = "defaults write com.apple.dock showLaunchpadGestureEnabled -int 0 && killall Dock"
    static let restoreSystemGestureCommand = "defaults write com.apple.dock showLaunchpadGestureEnabled -int 1 && killall Dock"

    var onTrigger: (() -> Void)?
    var onGlobalPinch: (() -> Void)?
    var isGlobalPinchListening: Bool { pinchMonitor.isListening }

    private let pinchMonitor = TrackpadPinchMonitor()
    private var hotCornerTimer: Timer?
    private var currentHotCorner: HotCornerPosition = .off
    private var hotCornerCooldown = false

    private init() {
        pinchMonitor.onPinch = { [weak self] in self?.onGlobalPinch?() }
        pinchMonitor.onListeningChanged = { [weak self] _ in
            if let self { NotificationCenter.default.post(name: Self.globalPinchListeningDidChange, object: self) }
        }
    }
    deinit { stopHotCornerMonitor() }

    func configureGlobalPinch(enabled: Bool) { pinchMonitor.configure(enabled: enabled) }

    func configure(hotCorner: HotCornerPosition) {
        currentHotCorner = hotCorner; stopHotCornerMonitor()
        guard hotCorner != .off else { return }
        hotCornerTimer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { [weak self] _ in self?.checkHotCorner() }
        hotCornerTimer?.tolerance = 0.06
    }

    private func stopHotCornerMonitor() { hotCornerTimer?.invalidate(); hotCornerTimer = nil }

    private func checkHotCorner() {
        guard currentHotCorner != .off else { return }
        let m = NSEvent.mouseLocation
        guard let f = NSScreen.screens.first(where: { NSMouseInRect(m, $0.frame, false) })?.frame else { return }
        func inZone(_ margin: CGFloat) -> Bool {
            switch currentHotCorner {
            case .off: return false
            case .topLeft: return m.x <= f.minX + margin && m.y >= f.maxY - margin
            case .topRight: return m.x >= f.maxX - margin && m.y >= f.maxY - margin
            case .bottomLeft: return m.x <= f.minX + margin && m.y <= f.minY + margin
            case .bottomRight: return m.x >= f.maxX - margin && m.y <= f.minY + margin
            }
        }
        if inZone(5) {
            if !hotCornerCooldown { hotCornerCooldown = true; onTrigger?() }
        } else if hotCornerCooldown && !inZone(44) {
            hotCornerCooldown = false
        }
    }

    static func isSystemLaunchpadGestureDisabled() -> Bool {
        let proc = Process(); proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = ["read", "com.apple.dock", "showLaunchpadGestureEnabled"]
        let pipe = Pipe(); proc.standardOutput = pipe; proc.standardError = Pipe()
        guard (try? proc.run()) != nil else { return false }
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); proc.waitUntilExit()
        guard proc.terminationStatus == 0, let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return text == "0" || text.lowercased() == "false"
    }

    static func setSystemLaunchpadGesture(disabled: Bool, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process(); proc.executableURL = URL(fileURLWithPath: "/bin/sh")
            proc.arguments = ["-c", disabled ? disableSystemGestureCommand : restoreSystemGestureCommand]
            proc.standardOutput = Pipe(); proc.standardError = Pipe()
            let ok = ((try? proc.run()) != nil) && { proc.waitUntilExit(); return proc.terminationStatus == 0 }()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { completion(ok && isSystemLaunchpadGestureDisabled() == disabled) }
        }
    }
}
