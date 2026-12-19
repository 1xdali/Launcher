import AppKit
import Foundation

enum IconStyle: String, Codable, CaseIterable {
    case standard = "default", clear = "clear"
    var displayName: String { self == .standard ? L("Default", "默认") : L("Clear", "透明") }
}

enum HotCornerPosition: String, Codable, CaseIterable {
    case off, topLeft, topRight, bottomLeft, bottomRight
    var displayName: String {
        switch self {
        case .off: return L("Off", "关闭")
        case .topLeft: return L("Top Left", "左上角")
        case .topRight: return L("Top Right", "右上角")
        case .bottomLeft: return L("Bottom Left", "左下角")
        case .bottomRight: return L("Bottom Right", "右下角")
        }
    }
}

enum OpenOnScreen: String, Codable, CaseIterable {
    case screenWithPointer = "pointer", mainScreen = "main"
    var displayName: String { self == .screenWithPointer ? L("Screen with the Pointer", "指针所在屏幕") : L("Main Screen", "主屏幕") }
}

enum CloseWhenInactive: String, Codable, CaseIterable {
    case never, immediately, oneMinute, fiveMinutes
    var displayName: String {
        switch self {
        case .never: return L("Never", "从不")
        case .immediately: return L("Immediately", "立即")
        case .oneMinute: return L("After 1 Minute", "1 分钟后")
        case .fiveMinutes: return L("After 5 Minutes", "5 分钟后")
        }
    }
    var delaySeconds: TimeInterval? {
        switch self { case .never: nil; case .immediately: 0; case .oneMinute: 60; case .fiveMinutes: 300 }
    }
}

enum DockIconStyle: String, Codable, CaseIterable {
    case rocket, grid, layers
    var displayName: String {
        switch self {
        case .rocket: return L("Rocket", "火箭")
        case .grid: return L("Grid", "网格")
        case .layers: return L("Layers", "层叠")
        }
    }
}

struct AppItem: Codable, Equatable, Hashable {
    var id: String
    var name: String
    var localizedName: String
    var bundleIdentifier: String?
    var path: String
    var displayTitle: String { localizedName.isEmpty ? name : localizedName }
}

struct FolderItem: Codable, Equatable, Hashable {
    var id: String
    var name: String
    var apps: [AppItem]
    init(id: String = UUID().uuidString, name: String, apps: [AppItem]) {
        self.id = id; self.name = name; self.apps = apps
    }
}

enum GridItem: Codable, Equatable, Hashable {
    case app(AppItem)
    case folder(FolderItem)
    var id: String { switch self { case .app(let a): return "app:\(a.id)"; case .folder(let f): return "folder:\(f.id)" } }
    var title: String { switch self { case .app(let a): return a.displayTitle; case .folder(let f): return f.name } }
}

struct PageModel: Codable, Equatable {
    var id: String
    var items: [GridItem]
    init(id: String = UUID().uuidString, items: [GridItem] = []) { self.id = id; self.items = items }
}

struct LayoutState: Codable, Equatable {
    static let currentSchemaVersion = 2
    var schemaVersion: Int
    var pages: [PageModel]
    init(pages: [PageModel], schemaVersion: Int = LayoutState.currentSchemaVersion) {
        self.schemaVersion = schemaVersion; self.pages = pages
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        pages = try c.decode([PageModel].self, forKey: .pages)
    }
}

enum AppLanguage: String, Codable, CaseIterable {
    case system, english, simplifiedChinese
    static var current: AppLanguage = .system
    var usesChinese: Bool {
        switch self {
        case .system: return Locale.preferredLanguages.first?.hasPrefix("zh") == true
        case .english: return false
        case .simplifiedChinese: return true
        }
    }
}

func L(_ english: String, _ chinese: String) -> String { AppLanguage.current.usesChinese ? chinese : english }

struct LauncherPreferences: Codable, Equatable {
    static let defaultGridColumns = 7
    static let defaultGridRows = 5
    static let gridColumnsRange = 4...10
    static let gridRowsRange = 3...8

    var language: AppLanguage = .system
    var launchAtLogin = false
    var hideMenuBarIcon = false
    var hotCorner: HotCornerPosition = .bottomLeft
    var pinchGestureEnabled = false
    var openOnScreen: OpenOnScreen = .screenWithPointer
    var closeWhenInactive: CloseWhenInactive = .immediately
    var dockIconStyle: DockIconStyle = .grid
    var keepInDock = true
    var alwaysUseDarkDockVariant = false

    var gridColumns = Self.defaultGridColumns
    var gridRows = Self.defaultGridRows
    var dimBackground = false
    var customWallpaperFilename: String?
    var showDock = true
    var showLiveIcons = true
    var showAppNames = true
    var iconStyle: IconStyle = .standard
    var showRunningIndicator = false
    var showNotificationBadges = true

    var clampedGridColumns: Int { min(Self.gridColumnsRange.upperBound, max(Self.gridColumnsRange.lowerBound, gridColumns)) }
    var clampedGridRows: Int { min(Self.gridRowsRange.upperBound, max(Self.gridRowsRange.lowerBound, gridRows)) }
    var pageCapacity: Int { clampedGridColumns * clampedGridRows }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        language = (try? c.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? .system
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        hideMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .hideMenuBarIcon) ?? false
        hotCorner = try c.decodeIfPresent(HotCornerPosition.self, forKey: .hotCorner) ?? .bottomLeft
        pinchGestureEnabled = try c.decodeIfPresent(Bool.self, forKey: .pinchGestureEnabled) ?? false
        openOnScreen = try c.decodeIfPresent(OpenOnScreen.self, forKey: .openOnScreen) ?? .screenWithPointer
        closeWhenInactive = try c.decodeIfPresent(CloseWhenInactive.self, forKey: .closeWhenInactive) ?? .immediately
        dockIconStyle = try c.decodeIfPresent(DockIconStyle.self, forKey: .dockIconStyle) ?? .grid
        keepInDock = try c.decodeIfPresent(Bool.self, forKey: .keepInDock) ?? true
        alwaysUseDarkDockVariant = try c.decodeIfPresent(Bool.self, forKey: .alwaysUseDarkDockVariant) ?? false
        let rawCols = try c.decodeIfPresent(Int.self, forKey: .gridColumns) ?? Self.defaultGridColumns
        let rawRows = try c.decodeIfPresent(Int.self, forKey: .gridRows) ?? Self.defaultGridRows
        gridColumns = min(Self.gridColumnsRange.upperBound, max(Self.gridColumnsRange.lowerBound, rawCols))
        gridRows = min(Self.gridRowsRange.upperBound, max(Self.gridRowsRange.lowerBound, rawRows))
        dimBackground = try c.decodeIfPresent(Bool.self, forKey: .dimBackground) ?? false
        customWallpaperFilename = try c.decodeIfPresent(String.self, forKey: .customWallpaperFilename)
        showDock = try c.decodeIfPresent(Bool.self, forKey: .showDock) ?? true
        showLiveIcons = try c.decodeIfPresent(Bool.self, forKey: .showLiveIcons) ?? true
        showAppNames = try c.decodeIfPresent(Bool.self, forKey: .showAppNames) ?? true
        if let raw = try c.decodeIfPresent(String.self, forKey: .iconStyle) { iconStyle = IconStyle(rawValue: raw) ?? .clear }
        showRunningIndicator = try c.decodeIfPresent(Bool.self, forKey: .showRunningIndicator) ?? false
        showNotificationBadges = try c.decodeIfPresent(Bool.self, forKey: .showNotificationBadges) ?? true
    }
}

extension NSColor {
    convenience init?(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#4DA6FF" }
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}
