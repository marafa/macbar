import AppKit
import ApplicationServices
import EventKit

enum Permission: String, CaseIterable, Identifiable {
    case accessibility, screenRecording, fullDiskAccess, calendars

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility: return "Accessibility"
        case .screenRecording: return "Screen Recording"
        case .fullDiskAccess: return "Full Disk Access"
        case .calendars: return "Calendars"
        }
    }

    var purpose: String {
        switch self {
        case .accessibility: return "Required. Raise, minimize, close and zoom windows; read focus and window lists."
        case .screenRecording: return "Required for window titles and live previews. Nothing is recorded."
        case .fullDiskAccess: return "Optional. Show the Trash item count."
        case .calendars: return "Optional. Show upcoming events in the clock's calendar."
        }
    }

    var isRequired: Bool { self == .accessibility || self == .screenRecording }

    var isGranted: Bool {
        switch self {
        case .accessibility: return AXIsProcessTrusted()
        case .screenRecording: return CGPreflightScreenCaptureAccess()
        case .fullDiskAccess:
            let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path
            return (try? FileManager.default.contentsOfDirectory(atPath: trash)) != nil
        case .calendars: return EKEventStore.authorizationStatus(for: .event) == .fullAccess
        }
    }

    private var settingsAnchor: String {
        switch self {
        case .accessibility: return "Privacy_Accessibility"
        case .screenRecording: return "Privacy_ScreenCapture"
        case .fullDiskAccess: return "Privacy_AllFiles"
        case .calendars: return "Privacy_Calendars"
        }
    }

    func request() {
        switch self {
        case .accessibility:
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) { openSettings() }
        case .screenRecording:
            if !CGRequestScreenCaptureAccess() { openSettings() }
        case .fullDiskAccess:
            openSettings()
        case .calendars:
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                EKEventStore().requestFullAccessToEvents { _, _ in }
            } else {
                openSettings()
            }
        }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(settingsAnchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    static var requiredGranted: Bool { allCases.filter(\.isRequired).allSatisfy(\.isGranted) }
}
