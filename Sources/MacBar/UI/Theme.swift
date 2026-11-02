import AppKit
import MacBarCore

extension RGBA {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }

    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? .gray
        self.init(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), Double(c.alphaComponent))
    }
}

enum Theme {
    static func current(settings: BarSettings, nowPlaying: RGBA?) -> Palette {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return Palettes.palette(for: settings, darkAppearance: dark,
                                accent: RGBA(NSColor.controlAccentColor), nowPlaying: nowPlaying)
    }

    static let badgeColor = NSColor.systemRed
}

enum IconProvider {
    private static var cache: [String: NSImage] = [:]
    private static var overridesDir: URL { SettingsStore.supportDirectory.appendingPathComponent("Icons") }

    private static func override(_ name: String) -> NSImage? {
        let url = overridesDir.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? NSImage(contentsOf: url) : nil
    }

    static func icon(for app: AppInfo) -> NSImage {
        let key = "app:" + app.id
        if let cached = cache[key] { return cached }
        let image = override(IconOverrides.fileName(forBundleID: app.bundleID))
            ?? app.runningApplication?.icon
            ?? app.bundleURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
        cache[key] = image
        return image
    }

    static func icon(forPath path: String) -> NSImage {
        let key = "path:" + path
        if let cached = cache[key] { return cached }
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        var image: NSImage?
        if path.hasSuffix(".app"), let bundleID = Bundle(path: path)?.bundleIdentifier {
            image = override(IconOverrides.fileName(forBundleID: bundleID))
        } else if isDir.boolValue {
            image = override(IconOverrides.fileName(forFolder: path, home: NSHomeDirectory()))
        }
        let result = image ?? NSWorkspace.shared.icon(forFile: path)
        cache[key] = result
        return result
    }

    static func trash(full: Bool) -> NSImage {
        override(IconOverrides.trash(full: full))
            ?? NSImage(systemSymbolName: full ? "trash.fill" : "trash", accessibilityDescription: "Trash")!
    }

    static func invalidate() { cache.removeAll() }
}
