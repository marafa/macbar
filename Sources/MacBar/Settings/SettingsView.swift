import AppKit
import Carbon
import MacBarCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsHosting {
    static func make(store: SettingsStore, coordinator: Coordinator) -> NSViewController {
        NSHostingController(rootView: SettingsView(store: store, apps: coordinator.appsModel)
            .frame(minWidth: 740, minHeight: 560))
    }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var apps: AppsModel
    @State private var pane: Pane = .general

    enum Pane: String, CaseIterable, Identifiable {
        case general, appearance, apps, favorites, clock, status, shortcuts, permissions, advanced

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: return "General"
            case .appearance: return "Appearance"
            case .apps: return "Apps"
            case .favorites: return "Favorites"
            case .clock: return "Clock"
            case .status: return "Status Items"
            case .shortcuts: return "Shortcuts"
            case .permissions: return "Permissions"
            case .advanced: return "Advanced"
            }
        }

        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .appearance: return "paintbrush"
            case .apps: return "square.grid.2x2"
            case .favorites: return "star"
            case .clock: return "clock"
            case .status: return "menubar.rectangle"
            case .shortcuts: return "keyboard"
            case .permissions: return "lock.shield"
            case .advanced: return "wrench.and.screwdriver"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Every pane stays visible across the top; a TabView collapses extras into an overflow menu.
            HStack(spacing: 2) {
                ForEach(Pane.allCases) { p in
                    Button { pane = p } label: {
                        VStack(spacing: 3) {
                            Image(systemName: p.icon).font(.system(size: 17))
                            Text(p.title).font(.caption).lineLimit(1)
                        }
                        .frame(width: 78, height: 48)
                        .foregroundStyle(pane == p ? Color.accentColor : Color.primary)
                        .background(RoundedRectangle(cornerRadius: 7)
                            .fill(pane == p ? Color.accentColor.opacity(0.16) : Color.clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Divider()
            content
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .general: GeneralPane(store: store)
        case .appearance: AppearancePane(store: store)
        case .apps: AppsPane(store: store, apps: apps)
        case .favorites: FavoritesPane(store: store)
        case .clock: ClockPane(store: store)
        case .status: StatusPane(store: store)
        case .shortcuts: ShortcutsPane(store: store)
        case .permissions: PermissionsPane()
        case .advanced: AdvancedPane(store: store)
        }
    }
}

// MARK: - General

struct GeneralPane: View {
    @ObservedObject var store: SettingsStore

    private var startLabel: String { store.settings.edge.isVertical ? "Pin top" : "Pin left" }
    private var endLabel: String { store.settings.edge.isVertical ? "Pin bottom" : "Pin right" }

    var body: some View {
        Form {
            Section("Preset") {
                HStack {
                    Button("Dock") { store.update { $0.apply(.dock) } }
                    Button("Taskbar") { store.update { $0.apply(.taskbar) } }
                    Spacer()
                    Text(store.settings.matches(.dock) ? "Dock" : store.settings.matches(.taskbar) ? "Taskbar" : "Custom")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Position") {
                Picker("Edge", selection: $store.settings.edge) {
                    ForEach(BarEdge.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle(startLabel, isOn: $store.settings.pinStart)
                Toggle(endLabel, isOn: $store.settings.pinEnd)
                Toggle("Center app tiles", isOn: $store.settings.centerAlignment)
                OffsetRow(label: "Top offset", value: $store.settings.pinTopOffset)
                OffsetRow(label: "Right offset", value: $store.settings.pinRightOffset)
                OffsetRow(label: "Bottom offset", value: $store.settings.pinBottomOffset)
                OffsetRow(label: "Left offset", value: $store.settings.pinLeftOffset)
            }
            Section("Size") {
                Picker("Size", selection: $store.settings.size) {
                    ForEach(BarSize.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                if store.settings.size == .custom {
                    Slider(value: $store.settings.customSize, in: 0...1) { Text("Small – Huge") }
                }
                Stepper("Rows: \(store.settings.rows)", value: $store.settings.rows, in: 1...5)
                Text("Drag the bar's inner edge to resize it. Hold Option while dragging to change rows.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Displays") {
                Picker("Show on", selection: $store.settings.displayTarget) {
                    Text("Main screen (active menu bar)").tag("main")
                    Text("Primary screen").tag("primary")
                    Text("All screens").tag("all")
                    ForEach(NSScreen.screens, id: \.self) { screen in
                        Text(screen.localizedName).tag("display:" + (screen.displayUUID ?? ""))
                    }
                }
                Toggle("Mirror mode (same apps on every screen)", isOn: $store.settings.mirrorMode)
                    .disabled(store.settings.displayTarget != "all")
                Toggle("Show only apps on the current Space", isOn: $store.settings.currentSpaceOnly)
            }
            Section("Behavior") {
                Toggle("Keep windows from going under the bar", isOn: $store.settings.keepWindowsClear)
                    .disabled(store.settings.autoHide)
                Text("macOS only lets its own Dock reserve screen space, so MacBar moves or shrinks windows that overlap the bar.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Automatically hide and show the bar", isOn: $store.settings.autoHide)
                if store.settings.autoHide {
                    Slider(value: $store.settings.autoHideDelay, in: 0...2) {
                        Text("Hide delay \(String(format: "%.1f", store.settings.autoHideDelay))s")
                    }
                }
                Toggle("Launch at login", isOn: $store.settings.launchAtLogin)
                Toggle("Hide Apple's Dock", isOn: $store.settings.hideAppleDock)
                Text("Hiding the Dock sets its reveal delay very high and restarts it. Turning this off restores it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct OffsetRow: View {
    let label: String
    @Binding var value: Int

    var body: some View {
        Stepper("\(label): \(value) pt", value: $value, in: 0...100)
    }
}

// MARK: - Appearance

struct AppearancePane: View {
    @ObservedObject var store: SettingsStore

    private func color(_ kp: WritableKeyPath<BarSettings, RGBA>) -> Binding<Color> {
        Binding(get: { Color(nsColor: store.settings[keyPath: kp].nsColor) },
                set: { c in store.update { $0[keyPath: kp] = RGBA(NSColor(c)) } })
    }

    var body: some View {
        Form {
            Section("Theme") {
                Picker("Theme", selection: $store.settings.theme) {
                    Text("System").tag(ThemeKind.system)
                    Text("Light").tag(ThemeKind.light)
                    Text("Dark").tag(ThemeKind.dark)
                    Text("Platinum Neue").tag(ThemeKind.platinumNeue)
                    Text("Now Playing").tag(ThemeKind.nowPlaying)
                    Text("Custom").tag(ThemeKind.custom)
                }
                if store.settings.theme == .nowPlaying {
                    Text("Colors come from the current Music album art, falling back to System.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if store.settings.theme == .custom {
                    ColorPicker("Background", selection: color(\.customBackground), supportsOpacity: false)
                    ColorPicker("Foreground", selection: color(\.customForeground), supportsOpacity: false)
                    ColorPicker("Highlight", selection: color(\.customHighlight))
                }
                Slider(value: $store.settings.opacity, in: 0.05...1) {
                    Text("Opacity \(Int(store.settings.opacity * 100))%")
                }
            }
            Section("Tiles") {
                Toggle("Show app titles", isOn: $store.settings.showAppTitles)
                Toggle("Show separators in the favorites area", isOn: $store.settings.showFavoriteSeparators)
                Toggle("Show window count on grouped tiles", isOn: $store.settings.showWindowCount)
                Toggle("Use app icon for windows (otherwise the document icon)", isOn: $store.settings.useAppIconForWindows)
                Toggle("Single-window apps show the window title", isOn: $store.settings.singleWindowUsesTitle)
                Toggle("Developer mode (show PID and window ID)", isOn: $store.settings.developerMode)
            }
            Section("Custom icons") {
                Text("Put PNG files in Icons named by bundle ID (com.apple.Safari.png), or Folder.png, FolderDesktop.png, TrashEmpty.png, TrashFull.png and similar.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Open Icons Folder") {
                    NSWorkspace.shared.open(SettingsStore.supportDirectory.appendingPathComponent("Icons"))
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Apps

struct AppsPane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var apps: AppsModel

    private struct Row: Identifiable, Orderable {
        let id: String
        let name: String
        let url: URL?
        let launch: Date
        var orderID: String { id }
        var orderName: String { name }
        var orderLaunchDate: Date { launch }
        var orderTieBreaker: Int { 0 }
    }

    private var rows: [Row] {
        var byID: [String: Row] = [:]
        for app in apps.apps where !app.bundleID.isEmpty {
            byID[app.bundleID] = Row(id: app.bundleID, name: app.name, url: app.bundleURL, launch: app.launchDate)
        }
        let s = store.settings
        for id in s.manualOrder + s.excludedApps + s.alwaysGroupApps + Array(s.renamedApps.keys) where byID[id] == nil {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
            byID[id] = Row(id: id, name: name, url: url, launch: .distantFuture)
        }
        return Ordering.sort(Array(byID.values), by: s.appOrder, manual: s.manualOrder)
    }

    private func renameBinding(_ id: String) -> Binding<String> {
        Binding(get: { store.settings.renamedApps[id] ?? "" },
                set: { v in store.update { $0.renamedApps[id] = v.isEmpty ? nil : v } })
    }

    private func groupBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { store.settings.alwaysGroupApps.contains(id) },
                set: { on in store.update { s in
                    s.alwaysGroupApps.removeAll { $0 == id }
                    if on { s.alwaysGroupApps.append(id) }
                } })
    }

    private func shownBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { !store.settings.excludedApps.contains(id) },
                set: { show in store.update { s in
                    s.excludedApps.removeAll { $0 == id }
                    if !show { s.excludedApps.append(id) }
                } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Form {
                Picker("Window grouping", selection: $store.settings.grouping) {
                    Text("Automatic (when out of room)").tag(WindowGrouping.automatic)
                    Text("Always").tag(WindowGrouping.always)
                    Text("Never").tag(WindowGrouping.never)
                }
                Picker("Application order", selection: $store.settings.appOrder) {
                    Text("Launch").tag(AppOrder.launch)
                    Text("Alphabetical").tag(AppOrder.alphabetical)
                    Text("Manual").tag(AppOrder.manual)
                }
                Picker("Clicking a grouped tile", selection: $store.settings.groupClick) {
                    Text("Opens its only window, or lists several").tag(GroupClick.smart)
                    Text("Always lists its windows").tag(GroupClick.list)
                    Text("Brings the app forward").tag(GroupClick.activate)
                }
                Toggle("Clicking the active app hides it", isOn: $store.settings.clickingActiveAppHidesIt)
                Toggle("Exclude apps without windows", isOn: $store.settings.excludeAppsWithoutWindows)
                Toggle("Flash apps when their badge count goes up", isOn: $store.settings.flashOnNewBadge)
                Toggle("Show window previews on hover", isOn: $store.settings.showPreviews)
                if store.settings.showPreviews {
                    Slider(value: $store.settings.previewDelay, in: 0...1.5) {
                        Text("Preview delay \(String(format: "%.2f", store.settings.previewDelay))s")
                    }
                }
                Toggle("Show track progress (Music, Spotify, VLC)", isOn: $store.settings.showAppPlayerProgress)
            }
            .formStyle(.grouped)
            .frame(height: 300)

            Text(store.settings.appOrder == .manual ? "Drag to reorder. Rename by typing a name." : "Switch order to Manual to drag apps into place.")
                .font(.caption).foregroundStyle(.secondary)
            List {
                ForEach(rows) { row in
                    HStack {
                        if let url = row.url {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                        }
                        Text(row.name).frame(width: 160, alignment: .leading)
                        TextField("Rename", text: renameBinding(row.id)).textFieldStyle(.roundedBorder)
                        Toggle("Group", isOn: groupBinding(row.id)).toggleStyle(.checkbox)
                            .help("Always show this app's windows and instances as one tile")
                        Toggle("Show", isOn: shownBinding(row.id)).toggleStyle(.checkbox)
                    }
                }
                .onMove { from, to in
                    let ids = rows.map(\.id)
                    var moved = ids
                    moved.move(fromOffsets: from, toOffset: to)
                    store.update { $0.manualOrder = moved; $0.appOrder = .manual }
                }
            }
        }
    }
}

// MARK: - Favorites

struct FavoritesPane: View {
    @ObservedObject var store: SettingsStore

    private func choose(_ apply: @escaping ([String]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK { apply(panel.urls.map(\.path)) }
    }

    var body: some View {
        Form {
            Section("Where favorites appear") {
                Picker("Show favorites in", selection: $store.settings.favoritesPlacement) {
                    Text("The bar").tag(FavoritesPlacement.bar)
                    Text("The MacBar menu").tag(FavoritesPlacement.menu)
                    Text("Both").tag(FavoritesPlacement.both)
                }
                if store.settings.favoritesPlacement.showsInMenu && !store.settings.menuAbout {
                    Text("The MacBar menu button is hidden. Turn it on in Status Items to reach this menu.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Favorites") {
                List {
                    ForEach(store.settings.favorites, id: \.self) { path in
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                            Text(FileManager.default.displayName(atPath: path))
                            Spacer()
                            Button { store.update { $0.favorites.removeAll { $0 == path } } } label: {
                                Image(systemName: "minus.circle")
                            }.buttonStyle(.borderless)
                        }
                    }
                    .onMove { store.settings.favorites.move(fromOffsets: $0, toOffset: $1) }
                }
                .frame(minHeight: 140)
                Button("Add…") { choose { paths in store.update { s in s.favorites += paths.filter { !s.favorites.contains($0) } } } }
                Text("Also: drag files onto the bar's favorites area, drag an app tile there, or use Services > Add to MacBar Favorites in Finder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Extra items in the MacBar menu") {
                List {
                    ForEach(store.settings.menuItems, id: \.self) { path in
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                            Text(FileManager.default.displayName(atPath: path))
                            Spacer()
                            Button { store.update { $0.menuItems.removeAll { $0 == path } } } label: {
                                Image(systemName: "minus.circle")
                            }.buttonStyle(.borderless)
                        }
                    }
                    .onMove { store.settings.menuItems.move(fromOffsets: $0, toOffset: $1) }
                }
                .frame(minHeight: 100)
                Button("Add…") { choose { paths in store.update { s in s.menuItems += paths.filter { !s.menuItems.contains($0) } } } }
                Toggle("List folders first in folder menus", isOn: $store.settings.foldersFirst)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Clock

struct ClockPane: View {
    @ObservedObject var store: SettingsStore
    @State private var timepieces = LoadedTimepiece.available()

    var body: some View {
        Form {
            Toggle("Show clock", isOn: $store.settings.showClock)
            Toggle("Show seconds", isOn: $store.settings.showSeconds)
            Text("Time and date format follow System Settings > General > Language & Region.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Show calendar when hovering the clock", isOn: $store.settings.showCalendarOnHover)
            Toggle("Show upcoming events", isOn: $store.settings.showCalendarEvents)
            if store.settings.showCalendarEvents && !Permission.calendars.isGranted {
                Button("Allow Calendar Access") { Permission.calendars.request() }
            }
            Picker("Timepiece", selection: $store.settings.timepiece) {
                Text("Built-in").tag("")
                ForEach(timepieces, id: \.self) { Text($0).tag($0) }
            }
            HStack {
                Button("Open Timepieces Folder") {
                    NSWorkspace.shared.open(LoadedTimepiece.directory)
                }
                Button("Reload") { timepieces = LoadedTimepiece.available() }
            }
            Text("A timepiece is a folder with Timepiece.plist (keys: Name, Face, HourHand, MinuteHand, SecondHand, Size) and the PNG files it names. Hands are drawn full-size over the face and rotated about the center.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Clicking the clock opens your default calendar app.").font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

// MARK: - Status items

struct MenuIconPicker: View {
    @ObservedObject var store: SettingsStore
    @State private var editingSymbol = false

    static let presets: [(String, String)] = [
        ("Grid", BarSettings.defaultMenuIcon), ("Command", "command"), ("Star", "star.fill"),
        ("Sparkles", "sparkles"), ("Bolt", "bolt.fill"), ("House", "house.fill"),
        ("Leaf", "leaf.fill"), ("Flame", "flame.fill"),
    ]

    private var choice: Binding<String> {
        Binding(
            get: {
                let icon = store.settings.menuIcon
                if icon.hasPrefix("/") { return "image" }
                return !editingSymbol && Self.presets.contains { $0.1 == icon } ? icon : "symbol"
            },
            set: { tag in
                editingSymbol = tag == "symbol"
                switch tag {
                case "image": chooseImage()
                case "symbol": if store.settings.menuIcon.hasPrefix("/") { store.settings.menuIcon = "" }
                default: store.settings.menuIcon = tag
                }
            })
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url { store.settings.menuIcon = url.path }
    }

    var body: some View {
        Picker("Menu button icon", selection: choice) {
            ForEach(Self.presets, id: \.1) { name, symbol in
                Label(name, systemImage: symbol).tag(symbol)
            }
            Divider()
            Text("SF Symbol…").tag("symbol")
            Text("Image file…").tag("image")
        }
        switch choice.wrappedValue {
        case "symbol":
            TextField("SF Symbol name", text: $store.settings.menuIcon, prompt: Text("e.g. globe"))
            Text("Any name from Apple's SF Symbols app. Unknown names show the default grid.")
                .font(.caption).foregroundStyle(.secondary)
        case "image":
            HStack {
                Text(URL(fileURLWithPath: store.settings.menuIcon).lastPathComponent).foregroundStyle(.secondary)
                Spacer()
                Button("Choose…") { chooseImage() }
            }
        default:
            EmptyView()
        }
    }
}

struct StatusPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Toggle("MacBar menu button", isOn: $store.settings.menuAbout)
            if store.settings.menuAbout { MenuIconPicker(store: store) }
            Toggle("Desktop switcher", isOn: $store.settings.showDesktops)
            Toggle("Devices (drives, Bluetooth, accessories)", isOn: $store.settings.showDevices)
            Toggle("Battery", isOn: $store.settings.showBattery)
            Toggle("Sound (middle-click to mute)", isOn: $store.settings.showSound)
            Toggle("Trash", isOn: $store.settings.showTrash)
            Toggle("Clock", isOn: $store.settings.showClock)
            Text("The desktop switcher works best with the \"Switch to Desktop N\" shortcuts turned on in System Settings > Keyboard > Keyboard Shortcuts > Mission Control.")
                .font(.caption).foregroundStyle(.secondary)
            Text("The Trash item count needs Full Disk Access, or Automation access to Finder.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

// MARK: - Shortcuts

struct ShortcutsPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("Keyboard") {
                Toggle("⌃⌥1 … ⌃⌥0 toggle the app or window in that position", isOn: $store.settings.positionalHotkeys)
                HotkeyRow(title: "Show or hide the bar", spec: $store.settings.toggleBarHotkey)
                HotkeyRow(title: "Open the MacBar menu", spec: $store.settings.showMenuHotkey)
            }
            Section("Activity") {
                Picker("Hold to show CPU and memory", selection: $store.settings.activityModifier) {
                    Text("Right Control").tag(ActivityModifier.rightControl)
                    Text("Left Control").tag(ActivityModifier.leftControl)
                    Text("Either Control").tag(ActivityModifier.control)
                    Text("Right Option").tag(ActivityModifier.rightOption)
                    Text("Either Option").tag(ActivityModifier.option)
                    Text("Right Command").tag(ActivityModifier.rightCommand)
                    Text("Either Command").tag(ActivityModifier.command)
                    Text("Fn").tag(ActivityModifier.function)
                    Text("Off").tag(ActivityModifier.disabled)
                }
            }
            Section("Mouse") {
                VStack(alignment: .leading, spacing: 3) {
                    Text("⌘-click: show in Finder")
                    Text("⌥-click: show or hide the app or window")
                    Text("⌥⌘-click: show only that app")
                    Text("⇧-click: quit the app")
                    Text("⇧⌘-click: force relaunch the app")
                    Text("Middle-click a tile: quit the app or close the window")
                    Text("Middle-click the bar: toggle auto-hide")
                    Text("⇧-click a preview: close that window")
                }
                .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct HotkeyRow: View {
    let title: String
    @Binding var spec: HotkeySpec?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button(recording ? "Type shortcut…" : Hotkeys.describe(spec)) { recording ? stop() : start() }
            if spec != nil { Button("Clear") { spec = nil } }
        }
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !mods.isEmpty else { return nil }
            spec = HotkeySpec(keyCode: UInt32(event.keyCode), modifiers: Hotkeys.carbonModifiers(mods))
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

// MARK: - Permissions

struct PermissionsPane: View {
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            ForEach(Permission.allCases) { p in
                PermissionRow(permission: p, tick: tick)
            }
            Text("Automation (Music, Spotify, VLC, Finder, System Events) is asked for the first time each is used.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .onReceive(timer) { _ in tick += 1 }
    }
}

struct PermissionRow: View {
    let permission: Permission
    let tick: Int

    var body: some View {
        let granted = permission.isGranted
        HStack(alignment: .top) {
            Image(systemName: granted ? "checkmark.circle.fill" : permission.isRequired ? "exclamationmark.circle.fill" : "circle")
                .foregroundStyle(granted ? .green : permission.isRequired ? .orange : .secondary)
            VStack(alignment: .leading) {
                Text(permission.title)
                Text(permission.purpose).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button("Grant…") { permission.request() } }
        }
    }
}

// MARK: - Advanced

struct AdvancedPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("Terminal-only keys") {
                Text("""
                    defaults write com.marafa.macbar <key> <value>
                    menuAbout -bool NO            hide the MacBar menu button
                    singleWindowUsesTitle -bool YES
                    showWindowCount -bool NO
                    useAppIconForWindows -bool NO
                    showAppPlayerProgress -bool NO
                    pinTopOffset / pinRightOffset / pinBottomOffset / pinLeftOffset -int 0…100
                    """)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                Text("Every setting in this window is stored under its own key, so any of them can be set this way. Relaunch MacBar to apply.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Files") {
                Button("Open Support Folder") { NSWorkspace.shared.open(SettingsStore.supportDirectory) }
            }
            Section("Reset") {
                Button("Reset All Settings…") {
                    let alert = NSAlert()
                    alert.messageText = "Reset all MacBar settings?"
                    alert.informativeText = "Favorites, renamed apps and every option go back to defaults."
                    alert.addButton(withTitle: "Reset")
                    alert.addButton(withTitle: "Cancel")
                    if alert.runModal() == .alertFirstButtonReturn { store.reset() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Welcome

enum WelcomeHosting {
    static func make(onDone: @escaping () -> Void) -> NSViewController {
        NSHostingController(rootView: WelcomeView(onDone: onDone).frame(width: 520))
    }
}

struct WelcomeView: View {
    let onDone: () -> Void
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Welcome to MacBar").font(.title2.bold())
            Text("MacBar needs a few permissions to show and control your windows. Grant them below; the list updates on its own.")
                .foregroundStyle(.secondary)
            ForEach(Permission.allCases) { p in PermissionRow(permission: p, tick: tick) }
            Text("After granting Screen Recording, macOS may ask you to quit and reopen MacBar.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(Permission.requiredGranted ? "Done" : "Continue Anyway") { onDone() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .onReceive(timer) { _ in tick += 1 }
    }
}
