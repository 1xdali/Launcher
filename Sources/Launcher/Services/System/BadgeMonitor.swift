import AppKit

/// Tracks running applications and Dock notification badges without Accessibility permissions.
final class BadgeMonitor {
    static let shared = BadgeMonitor()

    private(set) var runningBundleIDs: Set<String> = []
    private(set) var runningPaths: Set<String> = []
    private(set) var badgeLabels: [String: String] = [:]
    private let badgeQueue = DispatchQueue(label: "Launcher.badges", qos: .utility)
    private var badgeRefreshGeneration = 0

    var onUpdate: (() -> Void)?

    private init() {
        refreshRunningApps()
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(workspaceDidChange), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(workspaceDidChange), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }

    @objc private func workspaceDidChange(_ note: Notification) {
        refreshRunningApps()
        onUpdate?()
    }

    func refreshRunningApps() {
        var ids = Set<String>(), paths = Set<String>()
        for app in NSWorkspace.shared.runningApplications {
            if let bid = app.bundleIdentifier { ids.insert(bid) }
            // LaunchServices already supplies the path. Resolving it would touch running bundles in protected folders.
            if let path = app.bundleURL?.path {
                paths.insert(path)
            }
        }
        runningBundleIDs = ids
        runningPaths = paths
        refreshNotificationBadges()
    }

    func isRunning(_ app: AppItem) -> Bool {
        (app.bundleIdentifier.map { runningBundleIDs.contains($0) } ?? false) || runningPaths.contains(app.path)
    }

    func badgeText(for app: AppItem) -> String? {
        app.bundleIdentifier.flatMap { badgeLabels[$0] }
    }

    func refreshNotificationBadges() {
        guard LayoutStore.shared.preferences.showNotificationBadges else {
            if !badgeLabels.isEmpty { badgeLabels.removeAll() }
            return
        }
        badgeRefreshGeneration += 1
        let generation = badgeRefreshGeneration
        let pids = NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier == nil ? nil : $0.processIdentifier }
        badgeQueue.async { [weak self] in
            let parsed = Self.queryStatusLabels(for: pids)
            DispatchQueue.main.async {
                guard let self, generation == self.badgeRefreshGeneration, self.badgeLabels != parsed else { return }
                self.badgeLabels = parsed
                self.onUpdate?()
            }
        }
    }

    private static func queryStatusLabels(for pids: [pid_t]) -> [String: String] {
        guard !pids.isEmpty else { return [:] }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
        process.arguments = pids.flatMap { ["info", "-only", "bundleID", "-only", "StatusLabel", String($0), "--"] }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        var result: [String: String] = [:], currentID: String?
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("\"CFBundleIdentifier\"=") {
                currentID = quotedValue(t.dropFirst(21))
            } else if t.hasPrefix("\"StatusLabel\"=") {
                defer { currentID = nil }
                if let id = currentID, let r = t.range(of: "\"label\"="), let label = quotedValue(t[r.upperBound...]) {
                    result[id] = label
                }
            }
        }
        return result
    }

    private static func quotedValue(_ v: Substring) -> String? {
        guard v.first == "\"", let end = v.lastIndex(of: "\""), end > v.startIndex else { return nil }
        let s = v[v.index(after: v.startIndex)..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}
