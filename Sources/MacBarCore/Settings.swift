import Foundation

public enum BarEdge: String, Codable, CaseIterable, Sendable {
    case bottom, top, left, right
    public var isVertical: Bool { self == .left || self == .right }
}

public enum BarSize: String, Codable, CaseIterable, Sendable {
    case automatic, small, medium, large, huge, custom
}

public enum WindowGrouping: String, Codable, CaseIterable, Sendable {
    case always, never, automatic
}

/// What a plain left-click on a grouped tile does.
public enum GroupClick: String, Codable, CaseIterable, Sendable {
    /// One window: bring it up. Several: show the window list.
    case smart
    case list
    case activate
}

public enum FavoritesPlacement: String, Codable, CaseIterable, Sendable {
    case bar, menu, both
    public var showsInBar: Bool { self != .menu }
    public var showsInMenu: Bool { self != .bar }
}

public enum AppOrder: String, Codable, CaseIterable, Sendable {
    case launch, alphabetical, manual
}

public enum ThemeKind: String, Codable, CaseIterable, Sendable {
    case system, light, dark, platinumNeue, nowPlaying, custom
}

public enum ActivityModifier: String, Codable, CaseIterable, Sendable {
    case rightControl, leftControl, control, rightOption, option, rightCommand, command, function, disabled
}

public enum Preset: String, CaseIterable, Sendable {
    case dock, taskbar
}

public struct RGBA: Codable, Hashable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double
    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }
}

public struct HotkeySpec: Codable, Hashable, Sendable {
    /// Virtual key code (kVK_*).
    public var keyCode: UInt32
    /// Carbon modifier mask (cmdKey, optionKey, controlKey, shiftKey).
    public var modifiers: UInt32
    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode; self.modifiers = modifiers
    }
}

/// Every setting lives under its own top-level defaults key, so any of them can be
/// changed with `defaults write com.marafa.macbar <key> ...`.
public struct BarSettings: Codable, Equatable, Sendable {
    // Position and size
    public var edge: BarEdge = .bottom
    public var size: BarSize = .automatic
    /// 0...1 between Small and Huge, used when `size == .custom` (set by dragging the bar's edge).
    public var customSize: Double = 0.5
    public var rows: Int = 1
    /// Start = left (horizontal) or top (vertical); end = right or bottom.
    public var pinStart = true
    public var pinEnd = true
    public var pinTopOffset = 0
    public var pinRightOffset = 0
    public var pinBottomOffset = 0
    public var pinLeftOffset = 0
    public var centerAlignment = false
    public var displayTarget = "all"
    public var mirrorMode = false
    public var autoHide = true
    public var autoHideDelay = 0.4
    /// Move or shrink windows that slide under the bar (ignored while auto-hide is on).
    public var keepWindowsClear = true
    public var currentSpaceOnly = false

    // Apps and windows
    public var grouping: WindowGrouping = .automatic
    public var groupClick: GroupClick = .smart
    public var showAppTitles = true
    public var clickingActiveAppHidesIt = true
    public var appOrder: AppOrder = .launch
    public var manualOrder: [String] = []
    public var excludedApps: [String] = []
    /// Bundle IDs whose windows (and instances) always share one tile.
    public var alwaysGroupApps: [String] = []
    public var excludeAppsWithoutWindows = false
    public var renamedApps: [String: String] = [:]
    public var singleWindowUsesTitle = false
    public var showWindowCount = true
    public var useAppIconForWindows = true
    public var showAppPlayerProgress = true
    public var flashOnNewBadge = true
    public var showPreviews = true
    public var previewDelay = 0.35

    // Favorites and menu
    public var favorites: [String] = []
    public var showFavoriteSeparators = false
    public var favoritesPlacement: FavoritesPlacement = .bar
    public var menuAbout = true
    /// SF Symbol name, or an absolute path to an image file.
    public var menuIcon = BarSettings.defaultMenuIcon
    public var menuItems: [String] = []
    public var foldersFirst = true

    // Appearance
    public var theme: ThemeKind = .system
    public var customBackground = RGBA(0.15, 0.16, 0.18)
    public var customForeground = RGBA(0.95, 0.95, 0.95)
    public var customHighlight = RGBA(0.25, 0.5, 0.95)
    public var opacity = 0.85
    public var developerMode = false

    // Status items and clock
    public var showClock = true
    public var showSeconds = false
    public var showCalendarOnHover = true
    public var showCalendarEvents = true
    public var timepiece = ""
    public var showDevices = true
    public var showBattery = true
    public var showSound = true
    public var showTrash = true
    public var showDesktops = true

    // Shortcuts
    public var activityModifier: ActivityModifier = .rightControl
    public var positionalHotkeys = false
    public var toggleBarHotkey: HotkeySpec?
    public var showMenuHotkey: HotkeySpec?

    // System
    public var hideAppleDock = false
    public var launchAtLogin = false
    public var didShowWelcome = false

    public init() {}

    public static let defaultMenuIcon = "circle.grid.2x2.fill"

    public mutating func apply(_ preset: Preset) {
        switch preset {
        case .dock:
            rows = 1
            pinStart = false
            pinEnd = false
            showAppTitles = false
            grouping = .always
            groupClick = .activate
            showFavoriteSeparators = true
            showClock = false
            clickingActiveAppHidesIt = false
        case .taskbar:
            pinStart = true
            pinEnd = true
            showAppTitles = true
            grouping = .automatic
            groupClick = .smart
            showFavoriteSeparators = false
            showClock = true
            clickingActiveAppHidesIt = true
        }
    }

    public func matches(_ preset: Preset) -> Bool {
        var copy = self
        copy.apply(preset)
        return copy == self
    }

    public func offset(for edge: BarEdge) -> Int {
        switch edge {
        case .top: return pinTopOffset
        case .right: return pinRightOffset
        case .bottom: return pinBottomOffset
        case .left: return pinLeftOffset
        }
    }
}

/// Converts settings to and from flat property-list dictionaries (one key per field).
public enum SettingsCoding {
    public static let keys: [String] = Mirror(reflecting: BarSettings()).children.compactMap { $0.label }

    public static func dictionary(from settings: BarSettings) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(settings),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    /// Decodes stored values over the defaults. Values with the wrong type are ignored
    /// one key at a time instead of discarding everything.
    public static func decode(_ stored: [String: Any]) -> BarSettings {
        let base = dictionary(from: BarSettings())
        var merged = base
        for key in keys { if let value = stored[key] { merged[key] = value } }
        if let settings = try? decodeDictionary(merged) { return settings }

        var good = base
        for key in keys {
            guard let value = stored[key] else { continue }
            var trial = good
            trial[key] = value
            if (try? decodeDictionary(trial)) != nil { good = trial }
        }
        return (try? decodeDictionary(good)) ?? BarSettings()
    }

    private struct InvalidValue: Error {}

    private static func decodeDictionary(_ dict: [String: Any]) throws -> BarSettings {
        guard JSONSerialization.isValidJSONObject(dict) else { throw InvalidValue() }
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(BarSettings.self, from: data)
    }
}
