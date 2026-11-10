import AppKit
import IOKit
import MacBarCore

final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", modifiers: NSEvent.ModifierFlags = .command, image: NSImage? = nil,
         state: NSControl.StateValue = .off, enabled: Bool = true, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: enabled ? #selector(fire) : nil, keyEquivalent: key)
        target = self
        keyEquivalentModifierMask = modifiers
        self.image = image
        self.state = state
        isEnabled = enabled
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }

    /// Shown in place of the previous item while Option is held.
    static func alternate(_ title: String, handler: @escaping () -> Void) -> ActionItem {
        let item = ActionItem(title, modifiers: .option, handler: handler)
        item.isAlternate = true
        return item
    }
}

extension NSMenu {
    func header(_ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        addItem(item)
    }

    func separator() { addItem(.separator()) }

    func add(_ item: NSMenuItem) { addItem(item) }

    func submenu(_ title: String, image: NSImage? = nil, _ menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = image
        item.submenu = menu
        addItem(item)
    }
}

func menuIcon(_ image: NSImage) -> NSImage {
    let copy = image.copy() as? NSImage ?? image
    copy.size = NSSize(width: 16, height: 16)
    return copy
}

func symbolIcon(_ name: String) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)
}

/// Shows a menu on the side of `view` that faces the screen.
func popUp(_ menu: NSMenu, from view: NSView, edge: BarEdge) {
    let size = menu.size
    let point: NSPoint
    switch edge {
    case .bottom: point = NSPoint(x: 0, y: view.bounds.maxY + size.height + 4)
    case .top: point = NSPoint(x: 0, y: -4)
    case .left: point = NSPoint(x: view.bounds.maxX + 4, y: view.bounds.maxY)
    case .right: point = NSPoint(x: -size.width - 4, y: view.bounds.maxY)
    }
    menu.popUp(positioning: nil, at: point, in: view)
}

// MARK: - Folder menus

/// Lists a folder lazily; subfolders become submenus to any depth.
final class DirectoryMenu: NSMenu, NSMenuDelegate {
    let urls: [URL]
    let foldersFirst: Bool

    init(_ urls: [URL], title: String, foldersFirst: Bool) {
        self.urls = urls
        self.foldersFirst = foldersFirst
        super.init(title: title)
        delegate = self
        addItem(NSMenuItem(title: "Loading…", action: nil, keyEquivalent: ""))
    }

    convenience init(_ url: URL, foldersFirst: Bool) {
        self.init([url], title: FileManager.default.displayName(atPath: url.path), foldersFirst: foldersFirst)
    }

    required init(coder: NSCoder) { fatalError() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        removeAllItems()
        if urls.count == 1, let url = urls.first {
            add(ActionItem("Open \"\(FileManager.default.displayName(atPath: url.path))\"") {
                NSWorkspace.shared.open(url)
            })
            separator()
        }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .localizedNameKey]
        var entries: [(url: URL, name: String, folder: Bool)] = []
        var seen = Set<String>()
        for dir in urls {
            let children = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                                                         options: [.skipsHiddenFiles])) ?? []
            for child in children {
                let v = try? child.resourceValues(forKeys: Set(keys))
                let folder = v?.isDirectory == true && v?.isPackage != true
                var name = v?.localizedName ?? child.lastPathComponent
                if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
                guard seen.insert(name + (folder ? "/" : "")).inserted else { continue }
                entries.append((child, name, folder))
            }
        }
        entries.sort { a, b in
            if foldersFirst && a.folder != b.folder { return a.folder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        if entries.isEmpty {
            add(ActionItem("Empty", enabled: false) {})
            return
        }
        for entry in entries.prefix(400) {
            let icon = menuIcon(NSWorkspace.shared.icon(forFile: entry.url.path))
            if entry.folder {
                submenu(entry.name, image: icon, DirectoryMenu(entry.url, foldersFirst: foldersFirst))
            } else {
                add(ActionItem(entry.name, image: icon) { NSWorkspace.shared.open(entry.url) })
            }
        }
    }
}

// MARK: - System

enum SystemInfo {
    static var computerName: String { Host.current().localizedName ?? ProcessInfo.processInfo.hostName }

    static var modelIdentifier: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    static var modelName: String {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        defer { if entry != 0 { IOObjectRelease(entry) } }
        if entry != 0,
           let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
               .takeRetainedValue() as? Data {
            let name = String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
            if !name.isEmpty { return name }
        }
        return modelIdentifier
    }

    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
    }

    /// System Settings panes, discovered from their ExtensionKit bundles.
    static let settingsPanes: [(name: String, id: String)] = {
        let dir = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions")
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        var result: [(String, String)] = []
        for url in items where url.pathExtension == "appex" {
            guard let bundle = Bundle(url: url), let info = bundle.infoDictionary, let id = bundle.bundleIdentifier,
                  let attrs = info["EXAppExtensionAttributes"] as? [String: Any],
                  attrs["EXExtensionPointIdentifier"] as? String == "com.apple.Settings.extension.ui"
            else { continue }
            let localized = bundle.localizedInfoDictionary
            let name = localized?["CFBundleDisplayName"] as? String ?? info["CFBundleDisplayName"] as? String
                ?? localized?["CFBundleName"] as? String ?? info["CFBundleName"] as? String ?? id
            result.append((name, id))
        }
        return result.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }()

    static func openSettings(_ id: String? = nil) {
        if let id, let url = URL(string: "x-apple.systempreferences:\(id)") {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        }
    }
}

enum Power {
    private static func run(_ source: String) { AppleScriptRunner.run(source) }

    static func sleep() { run("tell application \"System Events\" to sleep") }
    static func restart(confirm: Bool) {
        run(confirm ? "tell application \"loginwindow\" to «event aevtrrst»" : "tell application \"System Events\" to restart")
    }
    static func shutDown(confirm: Bool) {
        run(confirm ? "tell application \"loginwindow\" to «event aevtrsdn»" : "tell application \"System Events\" to shut down")
    }
    static func logOut(confirm: Bool) {
        run(confirm ? "tell application \"loginwindow\" to «event aevtlogo»" : "tell application \"loginwindow\" to «event aevtrlgo»")
    }

    static func lockScreen() {
        if !Private.lockScreen() {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["displaysleepnow"]
            try? p.run()
        }
    }

    /// Opens the Force Quit Applications window (Command-Option-Escape).
    static func forceQuitPanel() {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: down)
            e?.flags = [.maskCommand, .maskAlternate]
            e?.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Builders

protocol MenuHost: AnyObject {
    var settingsStore: SettingsStore { get }
    var appsModel: AppsModel { get }
    func openSettingsWindow(pane: String?)
    func isFavorite(_ path: String) -> Bool
    func addFavorite(_ path: String)
    func removeFavorite(_ path: String)
    func renameApp(_ app: AppInfo)
    func excludeApp(_ app: AppInfo)
}

enum MenuBuilder {
    /// Folders become submenus; apps and files open.
    private static func addPathItem(_ menu: NSMenu, path: String, foldersFirst: Bool) {
        let url = URL(fileURLWithPath: path)
        let icon = menuIcon(IconProvider.icon(forPath: path))
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        let name = FileManager.default.displayName(atPath: path)
        if isDir.boolValue && url.pathExtension != "app" {
            menu.submenu(name, image: icon, DirectoryMenu(url, foldersFirst: foldersFirst))
        } else {
            menu.add(ActionItem(name, image: icon) { NSWorkspace.shared.open(url) })
        }
    }

    static func mainMenu(host: MenuHost) -> NSMenu {
        let settings = host.settingsStore.settings
        let menu = NSMenu()
        let user = NSFullUserName()
        menu.header(user.isEmpty ? NSUserName() : user)
        menu.separator()

        let computer = NSMenu()
        computer.header(SystemInfo.computerName)
        computer.header(SystemInfo.modelName)
        computer.header(SystemInfo.osVersion)
        computer.separator()
        computer.add(ActionItem("About This Mac") { SystemInfo.openSettings("com.apple.SystemProfiler.AboutExtension") })
        computer.add(ActionItem("System Information…") {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/System Information.app"))
        })
        computer.separator()
        computer.add(ActionItem("Lock Screen", key: "q", modifiers: [.control, .command]) { Power.lockScreen() })
        computer.add(ActionItem("Sleep") { Power.sleep() })
        computer.add(ActionItem("Restart…") { Power.restart(confirm: true) })
        computer.add(ActionItem.alternate("Restart") { Power.restart(confirm: false) })
        computer.add(ActionItem("Shut Down…") { Power.shutDown(confirm: true) })
        computer.add(ActionItem.alternate("Shut Down") { Power.shutDown(confirm: false) })
        computer.separator()
        computer.add(ActionItem("Log Out \(user)…") { Power.logOut(confirm: true) })
        computer.add(ActionItem.alternate("Log Out \(user)") { Power.logOut(confirm: false) })
        menu.submenu(SystemInfo.computerName, image: symbolIcon("desktopcomputer"), computer)

        let home = FileManager.default.homeDirectoryForCurrentUser
        let appDirs = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                       home.appendingPathComponent("Applications")]
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        menu.submenu("Applications", image: symbolIcon("square.grid.3x3"),
                     DirectoryMenu(appDirs, title: "Applications", foldersFirst: settings.foldersFirst))

        if settings.favoritesPlacement.showsInMenu && !settings.favorites.isEmpty {
            let favorites = NSMenu()
            for path in settings.favorites { addPathItem(favorites, path: path, foldersFirst: settings.foldersFirst) }
            menu.submenu("Favorites", image: symbolIcon("star"), favorites)
        }

        let panes = NSMenu()
        panes.add(ActionItem("Open System Settings") { SystemInfo.openSettings() })
        panes.separator()
        for pane in SystemInfo.settingsPanes {
            panes.add(ActionItem(pane.name) { SystemInfo.openSettings(pane.id) })
        }
        menu.submenu("System Settings", image: symbolIcon("gearshape"), panes)

        menu.separator()
        for name in ["Desktop", "Documents", "Downloads"] {
            let url = home.appendingPathComponent(name)
            menu.submenu(FileManager.default.displayName(atPath: url.path),
                         image: menuIcon(IconProvider.icon(forPath: url.path)),
                         DirectoryMenu(url, foldersFirst: settings.foldersFirst))
        }
        if !settings.menuItems.isEmpty {
            menu.separator()
            for path in settings.menuItems { addPathItem(menu, path: path, foldersFirst: settings.foldersFirst) }
        }

        menu.separator()
        menu.add(ActionItem("Force Quit…") { Power.forceQuitPanel() })
        menu.separator()
        menu.add(ActionItem("MacBar Settings…", key: ",") { host.openSettingsWindow(pane: nil) })
        menu.add(ActionItem("Quit MacBar") { NSApp.terminate(nil) })
        return menu
    }

    /// Window list for an app, with Space headers when windows span several Spaces.
    static func addWindowItems(_ menu: NSMenu, app: AppInfo, windows: [WindowInfo]) {
        let spaceNumbers = Dictionary(Private.desktopLayout().desktops.map { ($0.id, $0.number) }, uniquingKeysWith: { a, _ in a })
        let numbered = windows.map { w in (w, w.spaces.compactMap { spaceNumbers[$0] }.first) }
        let distinct = Set(numbered.compactMap(\.1))
        let grouped = distinct.count > 1
        let order = numbered.sorted { ($0.1 ?? Int.max) < ($1.1 ?? Int.max) }
        var lastSpace: Int?? = .none
        for (w, space) in (grouped ? order : numbered) {
            if grouped && lastSpace != .some(space) {
                menu.header(space.map { "Desktop \($0)" } ?? "Other")
                lastSpace = .some(space)
            }
            let title = (w.title.isEmpty ? app.name : w.title) + (w.isMinimized ? "  (minimized)" : "")
            let item = ActionItem(title, image: menuIcon(IconProvider.icon(for: app)),
                                  state: w.isFocused ? .on : .off) { WindowActions.raise(w, of: app) }
            menu.add(item)
        }
    }

    static func groupMenu(app: AppInfo, windows: [WindowInfo]) -> NSMenu {
        let menu = NSMenu()
        addWindowItems(menu, app: app, windows: windows)
        menu.separator()
        menu.add(ActionItem("Show \(app.name)", image: menuIcon(IconProvider.icon(for: app))) { WindowActions.activate(app) })
        menu.add(ActionItem("New Window") { WindowActions.reopen(app) })
        return menu
    }

    static func tileMenu(host: MenuHost, app: AppInfo, windows: [WindowInfo], window: WindowInfo?) -> NSMenu {
        let menu = NSMenu()
        if !windows.isEmpty {
            addWindowItems(menu, app: app, windows: windows)
            menu.separator()
        }
        if let window {
            menu.add(ActionItem(window.isMinimized ? "Restore" : "Minimize") {
                WindowActions.toggleMinimized(window, of: app)
            })
            menu.add(ActionItem("Zoom") { WindowActions.zoom(window) })
            menu.add(ActionItem("Toggle Full Screen") { WindowActions.toggleFullScreen(window) })
            menu.add(ActionItem("Close Window") { WindowActions.close(window) })
            menu.separator()
        }
        menu.add(ActionItem(windows.isEmpty ? "Open" : "New Window") { WindowActions.reopen(app) })
        menu.add(ActionItem(app.isHidden ? "Show" : "Hide") { WindowActions.toggleHidden(app) })
        menu.add(ActionItem("Hide Others") { WindowActions.showOnly(app) })
        menu.separator()
        if let path = app.bundleURL?.path {
            if host.isFavorite(path) {
                menu.add(ActionItem("Remove from Favorites") { host.removeFavorite(path) })
            } else {
                menu.add(ActionItem("Add to Favorites") { host.addFavorite(path) })
            }
        }
        menu.add(ActionItem("Show in Finder") { WindowActions.showInFinder(app, window: window) })
        if !app.bundleID.isEmpty {
            let grouped = host.settingsStore.settings.alwaysGroupApps.contains(app.bundleID)
            menu.add(ActionItem("Group Windows into One Tile", state: grouped ? .on : .off) {
                host.settingsStore.update { s in
                    if grouped { s.alwaysGroupApps.removeAll { $0 == app.bundleID } } else { s.alwaysGroupApps.append(app.bundleID) }
                }
            })
        }
        menu.add(ActionItem("Rename…") { host.renameApp(app) })
        menu.add(ActionItem("Exclude from MacBar") { host.excludeApp(app) })
        menu.separator()
        menu.add(ActionItem("Force Relaunch") { WindowActions.forceRelaunch(app) })
        menu.add(ActionItem("Quit") { WindowActions.quit(app) })
        menu.add(ActionItem.alternate("Force Quit") { WindowActions.forceQuit(app) })
        return menu
    }

    static func favoriteMenu(host: MenuHost, path: String) -> NSMenu {
        let url = URL(fileURLWithPath: path)
        let menu = NSMenu()
        menu.add(ActionItem("Open") { NSWorkspace.shared.open(url) })
        menu.add(ActionItem("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) })
        menu.separator()
        menu.add(ActionItem("Remove from Favorites") { host.removeFavorite(path) })
        return menu
    }

    static func barMenu(host: MenuHost, toggleAutoHide: @escaping () -> Void) -> NSMenu {
        let store = host.settingsStore
        let s = store.settings
        let menu = NSMenu()
        menu.add(ActionItem("MacBar Settings…", key: ",") { host.openSettingsWindow(pane: nil) })
        menu.separator()

        let position = NSMenu()
        for edge in BarEdge.allCases {
            position.add(ActionItem(edge.rawValue.capitalized, state: s.edge == edge ? .on : .off) {
                store.update { $0.edge = edge }
            })
        }
        menu.submenu("Position", position)

        let size = NSMenu()
        for option in BarSize.allCases where option != .custom {
            size.add(ActionItem(option.rawValue.capitalized, state: s.size == option ? .on : .off) {
                store.update { $0.size = option }
            })
        }
        menu.submenu("Size", size)

        let rows = NSMenu()
        for n in 1...5 {
            rows.add(ActionItem("\(n)", state: s.rows == n ? .on : .off) { store.update { $0.rows = n } })
        }
        menu.submenu("Rows", rows)

        let presets = NSMenu()
        presets.add(ActionItem("Dock", state: s.matches(.dock) ? .on : .off) { store.update { $0.apply(.dock) } })
        presets.add(ActionItem("Taskbar", state: s.matches(.taskbar) ? .on : .off) { store.update { $0.apply(.taskbar) } })
        menu.submenu("Preset", presets)

        menu.separator()
        menu.add(ActionItem("Auto-hide", state: s.autoHide ? .on : .off) { toggleAutoHide() })
        menu.add(ActionItem("Only Current Space", state: s.currentSpaceOnly ? .on : .off) {
            store.update { $0.currentSpaceOnly.toggle() }
        })
        menu.add(ActionItem("Hide Apple Dock", state: s.hideAppleDock ? .on : .off) {
            store.update { $0.hideAppleDock.toggle() }
        })
        menu.separator()
        menu.add(ActionItem("Quit MacBar") { NSApp.terminate(nil) })
        return menu
    }

    static func devicesMenu(_ devices: DevicesService) -> NSMenu {
        devices.refreshProfilerBatteries()
        let menu = NSMenu()
        let volumes = devices.volumes
        menu.header("Drives")
        if volumes.isEmpty { menu.add(ActionItem("No external drives", enabled: false) {}) }
        for v in volumes {
            let icon = v.url.map { menuIcon(NSWorkspace.shared.icon(forFile: $0.path)) }
            menu.add(ActionItem("⏏  \(v.name)", image: icon) { devices.eject(v) })
        }
        if volumes.count > 1 {
            menu.add(ActionItem("Eject All") { volumes.forEach(devices.eject) })
        }
        menu.separator()
        menu.header("Bluetooth")
        let bt = devices.bluetooth
        if bt.isEmpty { menu.add(ActionItem("No connected devices", enabled: false) {}) }
        for d in bt {
            menu.add(ActionItem(d.name + (d.battery.map { "  —  \($0)" } ?? ""), image: symbolIcon("dot.radiowaves.left.and.right")) {
                SystemInfo.openSettings("com.apple.BluetoothSettings")
            })
        }
        let accessories = devices.accessories
        if !accessories.isEmpty {
            menu.separator()
            menu.header("Accessories")
            for a in accessories {
                menu.add(ActionItem("\(a.name)  —  \(a.battery ?? "")", enabled: false) {})
            }
        }
        menu.separator()
        menu.add(ActionItem("Bluetooth Settings…") { SystemInfo.openSettings("com.apple.BluetoothSettings") })
        return menu
    }

    static func batteryMenu(_ info: BatteryInfo) -> NSMenu {
        let menu = NSMenu()
        let state = info.charging ? "Charging" : info.pluggedIn ? "Plugged In" : "On Battery"
        menu.header("Battery \(info.percent)%  —  \(state)")
        if let m = info.minutesRemaining { menu.header(String(format: "%d:%02d remaining", m / 60, m % 60)) }
        if let h = info.healthPercent { menu.header("Maximum capacity \(h)%") }
        if let c = info.cycleCount { menu.header("Cycle count \(c)") }
        menu.separator()
        menu.add(ActionItem("Battery Settings…") { SystemInfo.openSettings("com.apple.Battery-Settings.extension") })
        return menu
    }

    static func soundMenu(_ sound: SoundService, devices: DevicesService) -> NSMenu {
        devices.refreshProfilerBatteries()
        let menu = NSMenu()
        let sliderItem = NSMenuItem()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 28))
        let slider = VolumeSlider(sound: sound)
        slider.frame = NSRect(x: 18, y: 4, width: 184, height: 20)
        container.addSubview(slider)
        sliderItem.view = container
        menu.add(sliderItem)
        menu.add(ActionItem("Mute", state: sound.isMuted ? .on : .off) { sound.isMuted.toggle() })
        let batteries = devices.bluetooth.reduce(into: [String: String]()) { $0[$1.name] = $1.battery }
        let all = sound.devices
        menu.separator()
        menu.header("Output")
        let output = sound.defaultDevice(output: true)
        for d in all where d.hasOutput {
            let title = d.name + (batteries[d.name].map { "  —  \($0)" } ?? "")
            menu.add(ActionItem(title, image: symbolIcon(d.isBluetooth ? "headphones" : "speaker.wave.2"),
                                state: d.id == output ? .on : .off) { sound.setDefaultDevice(d.id, output: true) })
        }
        menu.separator()
        menu.header("Input")
        let input = sound.defaultDevice(output: false)
        for d in all where d.hasInput {
            menu.add(ActionItem(d.name, image: symbolIcon("mic"), state: d.id == input ? .on : .off) {
                sound.setDefaultDevice(d.id, output: false)
            })
        }
        menu.separator()
        menu.add(ActionItem("Sound Settings…") { SystemInfo.openSettings("com.apple.Sound-Settings.extension") })
        return menu
    }

    static func trashMenu(_ trash: TrashService) -> NSMenu {
        if trash.count == nil { trash.refreshFromFinder() }
        let menu = NSMenu()
        if let n = trash.count { menu.header(n == 1 ? "1 item" : "\(n) items") }
        menu.add(ActionItem("Open Trash") { trash.open() })
        menu.add(ActionItem("Empty Trash…", enabled: trash.isFull || trash.count == nil) {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "Empty the Trash?"
            alert.informativeText = "Items in the Trash will be deleted permanently. This can't be undone."
            alert.addButton(withTitle: "Empty Trash")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { trash.empty() }
        })
        return menu
    }
}

final class VolumeSlider: NSSlider {
    private let sound: SoundService

    init(sound: SoundService) {
        self.sound = sound
        super.init(frame: .zero)
        minValue = 0
        maxValue = 1
        doubleValue = Double(sound.volume)
        isContinuous = true
        target = self
        action = #selector(changed)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func changed() {
        sound.volume = Float(doubleValue)
        if sound.isMuted && doubleValue > 0 { sound.isMuted = false }
    }
}
