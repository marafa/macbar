import AppKit
import ApplicationServices

extension AXUIElement {
    func attribute<T>(_ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success, let value else { return nil }
        return value as? T
    }

    /// Like `attribute` but returns the AX error, for responsiveness checks.
    func probe(_ name: String) -> AXError {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value)
    }

    @discardableResult
    func set(_ name: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(self, name as CFString, value) == .success
    }

    @discardableResult
    func perform(_ action: String) -> Bool {
        AXUIElementPerformAction(self, action as CFString) == .success
    }

    var windowID: CGWindowID? { Private.windowID(of: self) }

    var windows: [AXUIElement] { attribute(kAXWindowsAttribute) ?? [] }

    var isMinimized: Bool { (attribute(kAXMinimizedAttribute) as NSNumber?)?.boolValue ?? false }

    var title: String? { attribute(kAXTitleAttribute) }

    var subrole: String? { attribute(kAXSubroleAttribute) }

    var documentURL: URL? {
        guard let s: String = attribute(kAXDocumentAttribute) else { return nil }
        return URL(string: s)
    }

    func setTimeout(_ seconds: Float) { AXUIElementSetMessagingTimeout(self, seconds) }

    static func app(_ pid: pid_t) -> AXUIElement { AXUIElementCreateApplication(pid) }
}
