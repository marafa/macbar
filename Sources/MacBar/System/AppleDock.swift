import Foundation

/// Keeps Apple's Dock running (badges are read from it) but pushes its reveal delay out
/// so it never appears.
enum AppleDock {
    private static let savedAutohideKey = "appleDockSavedAutohide"

    static var isHidden: Bool {
        (read("autohide-delay") as NSString?)?.doubleValue ?? 0 >= 999
    }

    static func hide() {
        guard !isHidden else { return }
        UserDefaults.standard.set(read("autohide") ?? "0", forKey: savedAutohideKey)
        run(["write", "com.apple.dock", "autohide", "-bool", "true"])
        run(["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        restartDock()
    }

    static func restore() {
        guard isHidden else { return }
        run(["delete", "com.apple.dock", "autohide-delay"])
        let saved = UserDefaults.standard.string(forKey: savedAutohideKey) ?? "0"
        run(["write", "com.apple.dock", "autohide", "-bool", saved == "1" ? "true" : "false"])
        UserDefaults.standard.removeObject(forKey: savedAutohideKey)
        restartDock()
    }

    private static func read(_ key: String) -> String? {
        let out = run(["read", "com.apple.dock", key])
        return out.status == 0 ? out.output.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    private static func restartDock() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        try? p.run()
    }

    @discardableResult
    private static func run(_ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return (-1, "") }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}
