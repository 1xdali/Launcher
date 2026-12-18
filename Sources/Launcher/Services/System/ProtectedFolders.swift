import Foundation

enum ProtectedFolders {
    private static let paths: [[String]] = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let iCloudDrive = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        return [home, iCloudDrive].flatMap { directory in
            ["Desktop", "Documents", "Downloads"].map { directory.appendingPathComponent($0).pathComponents }
        }
    }()

    static func contains(_ url: URL) -> Bool {
        let components = url.pathComponents
        return paths.contains { components.starts(with: $0) }
    }
}
