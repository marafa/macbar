import AppKit
import Combine
import MacBarCore

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var settings: BarSettings {
        didSet { if settings != oldValue { save() } }
    }

    private let defaults = UserDefaults.standard
    private var isSaving = false
    private var token: NSObjectProtocol?

    private init() {
        settings = SettingsCoding.decode(defaults.dictionaryRepresentation())
        // Keeps in-process writers in sync; `defaults write` from Terminal needs a relaunch.
        token = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                       object: defaults, queue: .main) { [weak self] _ in
            guard let self, !self.isSaving else { return }
            let fresh = SettingsCoding.decode(self.defaults.dictionaryRepresentation())
            if fresh != self.settings { self.settings = fresh }
        }
    }

    func update(_ change: (inout BarSettings) -> Void) {
        var copy = settings
        change(&copy)
        settings = copy
    }

    func reset() {
        isSaving = true
        for key in SettingsCoding.keys { defaults.removeObject(forKey: key) }
        isSaving = false
        settings = BarSettings()
    }

    private func save() {
        isSaving = true
        defer { isSaving = false }
        let dict = SettingsCoding.dictionary(from: settings)
        for key in SettingsCoding.keys {
            if let value = dict[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("MacBar", isDirectory: true)
    }

    static func ensureSupportDirectories() {
        for sub in ["Icons", "Timepieces"] {
            try? FileManager.default.createDirectory(at: supportDirectory.appendingPathComponent(sub),
                                                     withIntermediateDirectories: true)
        }
    }
}
