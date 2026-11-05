import AppKit
import MacBarCore

/// Switches Mission Control desktops. macOS has no working API for this, so it
/// presses the user's own Mission Control shortcuts.
enum DesktopSwitcher {
    private struct Shortcut { let key: CGKeyCode; let flags: CGEventFlags }

    private static let controlFn: CGEventFlags = [.maskControl, .maskSecondaryFn]

    static func switchTo(_ target: Desktop, layout: DesktopLayout, apps: [AppInfo]) {
        if let shortcut = shortcut(id: 117 + target.number, fallback: nil) {
            press(shortcut)
            return
        }
        // Raising a window on the target desktop makes macOS switch there.
        if let (window, app) = apps.lazy.flatMap({ app in app.windows.map { ($0, app) } })
            .first(where: { !$0.0.isMinimized && $0.0.spaces.contains(target.id) }) {
            WindowActions.raise(window, of: app)
            return
        }
        guard let steps = layout.steps(to: target), steps != 0,
              let step = steps > 0
                ? shortcut(id: 81, fallback: Shortcut(key: 124, flags: controlFn))
                : shortcut(id: 79, fallback: Shortcut(key: 123, flags: controlFn)) else { return }
        for i in 0..<abs(steps) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 * Double(i)) { press(step) }
        }
    }

    static var hasNumberShortcuts: Bool { shortcut(id: 118, fallback: nil) != nil }

    /// Reads com.apple.symbolichotkeys; returns the fallback when the entry was never customised.
    private static func shortcut(id: Int, fallback: Shortcut?) -> Shortcut? {
        let all = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        guard let entry = all?[String(id)] as? [String: Any] else { return fallback }
        guard (entry["enabled"] as? Bool) ?? false else { return nil }
        guard let params = (entry["value"] as? [String: Any])?["parameters"] as? [Int], params.count == 3
        else { return fallback }
        return Shortcut(key: CGKeyCode(params[1]), flags: CGEventFlags(rawValue: UInt64(params[2])))
    }

    private static func press(_ shortcut: Shortcut) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: shortcut.key, keyDown: down)
            event?.flags = shortcut.flags
            event?.post(tap: .cghidEventTap)
        }
    }

    static func openMissionControl() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
    }
}
