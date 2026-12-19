import AppKit
import QuartzCore

final class LauncherBackdropView: NSView {
    private static let systemWallpaper = URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic")
    private let fallbackBackdrop = NSVisualEffectView()
    private let imageView = NSView()
    private var requestedImageURL: URL?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        fallbackBackdrop.material = .fullScreenUI
        fallbackBackdrop.blendingMode = .behindWindow
        fallbackBackdrop.state = .active
        fallbackBackdrop.frame = bounds
        fallbackBackdrop.autoresizingMask = [.width, .height]
        addSubview(fallbackBackdrop)

        imageView.wantsLayer = true
        imageView.layer?.contentsGravity = .resizeAspectFill
        imageView.layer?.backgroundColor = NSColor.black.cgColor
        imageView.frame = bounds
        imageView.autoresizingMask = [.width, .height]
        imageView.isHidden = true
        addSubview(imageView)
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh(for screen: NSScreen? = nil) {
        let desktop = desktopWallpaper(for: screen ?? window?.screen ?? NSScreen.main)
        let custom = LayoutStore.shared.customWallpaperURL
        let url = custom ?? desktop
        guard requestedImageURL != url else { return }
        requestedImageURL = url
        load(url, isDesktop: custom == nil, fallback: custom == nil ? Self.systemWallpaper : desktop)
    }

    private func load(_ url: URL, isDesktop: Bool, fallback: URL) {
        let request = requestedImageURL
        IconRenderer.shared.loadWallpaper(at: url, isDesktop: isDesktop) { [weak self] image in
            guard let self, self.requestedImageURL == request else { return }
            if image == nil, fallback != url {
                self.load(fallback, isDesktop: true, fallback: Self.systemWallpaper)
                return
            }
            if image == nil { self.requestedImageURL = nil }
            self.display(image)
        }
    }

    private func display(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageView.layer?.contents = image
        imageView.isHidden = image == nil
        fallbackBackdrop.isHidden = image != nil
        CATransaction.commit()
    }

    private func desktopWallpaper(for screen: NSScreen?) -> URL {
        guard let screen, let url = NSWorkspace.shared.desktopImageURL(for: screen), url.isFileURL else {
            return Self.systemWallpaper
        }
        if url == Self.systemWallpaper { return sharedSequoiaStill() ?? url }

        return ProtectedFolders.contains(url) ? Self.systemWallpaper : url
    }

    private static var cachedSequoiaProvider: Bool?
    private static var cachedSequoiaCheckTime: CFTimeInterval = 0

    private func sharedSequoiaStill() -> URL? {
        // Cache Index.plist parse so opening Settings never blocks main thread on disk I/O.
        let now = CFAbsoluteTimeGetCurrent()
        let isSequoia: Bool
        if let cached = Self.cachedSequoiaProvider, now - Self.cachedSequoiaCheckTime < 15 {
            isSequoia = cached
        } else {
            let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
            let index = library.appendingPathComponent("Application Support/com.apple.wallpaper/Store/Index.plist")
            let matched: Bool = {
                guard let data = try? Data(contentsOf: index),
                      let store = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
                      (store["Displays"] as? [String: Any])?.isEmpty == true,
                      (store["Spaces"] as? [String: Any])?.isEmpty == true,
                      let shared = store["AllSpacesAndDisplays"] as? [String: Any],
                      let desktop = shared["Desktop"] as? [String: Any],
                      let content = desktop["Content"] as? [String: Any],
                      let choices = content["Choices"] as? [[String: Any]], choices.count == 1,
                      choices.first?["Provider"] as? String == "com.apple.wallpaper.choice.sequoia" else { return false }
                return true
            }()
            Self.cachedSequoiaProvider = matched
            Self.cachedSequoiaCheckTime = now
            isSequoia = matched
        }
        guard isSequoia else { return nil }

        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let filename = dark ? "thumbnail dark.heic" : "thumbnail light.heic"
        let directory = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions/WallpaperSequoiaExtension.appex/Contents/Resources")
        return directory.appendingPathComponent(filename)
    }
}
