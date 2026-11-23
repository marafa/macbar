import AppKit
import Combine
import MacBarCore
import ServiceManagement

final class Coordinator: NSObject, BarActionHandler, MenuHost {
    let settingsStore = SettingsStore.shared
    let appsModel = AppsModel()
    let badges = BadgeService()
    let player = PlayerService()
    let activity = ActivityService()
    let trash = TrashService()
    let sound = SoundService()
    let battery = BatteryService()
    let devices = DevicesService()

    private var bars: [BarController] = []
    private let previews = PreviewController()
    private let avoidance = WindowAvoidance()
    private let calendar = CalendarPanel()
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var renderScheduled = false
    private var previewShowTimer: Timer?
    private var previewHideTimer: Timer?
    private var calendarShowTimer: Timer?
    private var calendarHideTimer: Timer?
    private var clockTimer: Timer?
    private var lastBadgeCounts: [String: Int] = [:]
    private var badgesSeeded = false
    private var flashUntil: [String: Date] = [:]
    private var previous = BarSettings()
    private var appearanceObservation: NSKeyValueObservation?

    private var settings: BarSettings { settingsStore.settings }

    // MARK: Lifecycle

    func start() {
        SettingsStore.ensureSupportDirectories()
        WindowActions.model = appsModel
        previous = settings

        appsModel.$apps.sink { [weak self] apps in
            self?.clearFlashesForActiveApps(apps)
            self?.scheduleRender()
        }.store(in: &cancellables)
        appsModel.$activeSpaces.sink { [weak self] _ in self?.scheduleRender() }.store(in: &cancellables)
        appsModel.$desktops.sink { [weak self] _ in self?.scheduleRender() }.store(in: &cancellables)
        settingsStore.$settings.sink { [weak self] new in
            DispatchQueue.main.async { self?.settingsChanged(new) }
        }.store(in: &cancellables)

        badges.onChange = { [weak self] in self?.badgesChanged() }
        player.onChange = { [weak self] in self?.scheduleRender() }
        activity.onChange = { [weak self] in self?.scheduleRender() }
        activity.pids = { [weak self] in self?.appsModel.apps.map(\.pid) ?? [] }
        trash.onChange = { [weak self] in self?.scheduleRender() }
        sound.onChange = { [weak self] in self?.scheduleRender() }
        battery.onChange = { [weak self] in self?.scheduleRender() }
        devices.onChange = { [weak self] in self?.scheduleRender() }

        previews.onMouseExit = { [weak self] in self?.schedulePreviewHide() }
        calendar.onExit = { [weak self] in self?.scheduleCalendarHide() }
        calendar.openCalendarApp = { [weak self] in
            self?.calendar.orderOut(nil)
            CalendarApp.open()
        }

        appsModel.start()
        badges.start()
        player.start()
        activity.start()
        trash.start()
        sound.start()
        battery.start()
        devices.start()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeAppChanged),
                                                          name: NSWorkspace.didActivateApplicationNotification, object: nil)
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.invalidateAndRender() }
        }

        applySystemSettings(old: nil, new: settings)
        configureServices()
        registerHotkeys()
        rebuildBars()
        startClock()

        if !settings.didShowWelcome || !Permission.requiredGranted { showWelcome() }
    }

    private func settingsChanged(_ new: BarSettings) {
        let old = previous
        previous = new
        applySystemSettings(old: old, new: new)
        configureServices()
        if old.toggleBarHotkey != new.toggleBarHotkey || old.showMenuHotkey != new.showMenuHotkey
            || old.positionalHotkeys != new.positionalHotkeys {
            registerHotkeys()
        }
        if old.displayTarget != new.displayTarget || old.mirrorMode != new.mirrorMode { rebuildBars() }
        if old.showSeconds != new.showSeconds { startClock() }
        if old.timepiece != new.timepiece { calendar.model.loadTimepiece(named: new.timepiece) }
        scheduleRender()
    }

    private func applySystemSettings(old: BarSettings?, new: BarSettings) {
        if old?.hideAppleDock != new.hideAppleDock {
            DispatchQueue.global(qos: .userInitiated).async {
                if new.hideAppleDock { AppleDock.hide() } else if old != nil { AppleDock.restore() }
            }
        }
        if let old, old.launchAtLogin != new.launchAtLogin {
            do {
                if new.launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("MacBar: launch at login change failed: \(error.localizedDescription)")
            }
        }
        if old == nil { calendar.model.loadTimepiece(named: new.timepiece) }
    }

    private func configureServices() {
        player.enabled = settings.showAppPlayerProgress
        player.wantsArtwork = settings.theme == .nowPlaying
        activity.modifier = settings.activityModifier
        calendar.model.showEvents = settings.showCalendarEvents
    }

    @objc private func screensChanged() { rebuildBars() }

    @objc private func activeAppChanged() {
        if settings.displayTarget == "main", let main = NSScreen.main, bars.first?.screen != main { rebuildBars() }
    }

    // MARK: Bars

    private func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        switch settings.displayTarget {
        case "all": return screens
        case "primary": return [primary]
        case "main": return [NSScreen.main ?? primary]
        default:
            let uuid = settings.displayTarget.replacingOccurrences(of: "display:", with: "")
            return [screens.first { $0.displayUUID == uuid } ?? NSScreen.main ?? primary]
        }
    }

    private func rebuildBars() {
        let screens = targetScreens()
        let home = NSScreen.main ?? screens.first
        let wanted = screens.map { ($0.displayUUID ?? "\($0.hash)", $0 == home || screens.count == 1) }
        let current = bars.map { ($0.screen.displayUUID ?? "\($0.screen.hash)", $0.isHome) }
        if wanted.map(\.0) == current.map(\.0) && wanted.map(\.1) == current.map(\.1)
            && zip(bars, screens).allSatisfy({ $0.screen.frame == $1.frame }) {
            invalidateAndRender()
            return
        }
        bars.forEach { $0.close() }
        bars = screens.map { screen in
            let bar = BarController(screen: screen, isHome: screen == home || screens.count == 1)
            bar.handler = self
            return bar
        }
        invalidateAndRender()
    }

    private func invalidateAndRender() {
        bars.forEach { $0.invalidate() }
        scheduleRender()
    }

    func scheduleRender() {
        guard !renderScheduled else { return }
        renderScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.renderScheduled = false
            self?.render()
        }
    }

    private func screen(for window: WindowInfo) -> NSScreen? {
        let frame = window.appKitFrame
        let center = NSPoint(x: frame.midX, y: frame.midY)
        if let s = NSScreen.screens.first(where: { $0.frame.contains(center) }) { return s }
        return NSScreen.screens.max {
            $0.frame.intersection(frame).width * $0.frame.intersection(frame).height
                < $1.frame.intersection(frame).width * $1.frame.intersection(frame).height
        }
    }

    private func render() {
        let s = settings
        let palette = Theme.current(settings: s, nowPlaying: player.artworkColor)
        let primaryWidth = NSScreen.screens.first?.frame.width ?? 1440
        let visible = appsModel.apps.filter { !s.excludedApps.contains($0.bundleID) }
        let ordered = Ordering.sort(Self.mergeInstances(visible), by: s.appOrder, manual: s.manualOrder)
        let status = statusSnapshot()
        let now = Date()
        let flashing = Set(flashUntil.filter { $0.value > now }.keys)
        let splitByScreen = !s.mirrorMode && bars.count > 1
        let active = appsModel.activeSpaces

        for bar in bars {
            var entries: [BarAppEntry] = []
            for app in ordered {
                var windows = app.windows
                if splitByScreen {
                    let id = bar.screen.displayID
                    windows = windows.filter { screen(for: $0)?.displayID == id }
                }
                if s.currentSpaceOnly && !active.isEmpty {
                    windows = windows.filter { $0.spaces.isEmpty || !active.isDisjoint(with: $0.spaces) }
                }
                if windows.isEmpty {
                    if s.excludeAppsWithoutWindows { continue }
                    // Windows live on another screen or Space: show the app there instead.
                    if !app.windows.isEmpty && (splitByScreen || (s.currentSpaceOnly && !app.isActive)) { continue }
                    if splitByScreen && !bar.isHome && app.windows.isEmpty { continue }
                }
                entries.append(BarAppEntry(app: app, windows: windows))
            }
            var content = BarContent()
            content.entries = entries
            content.favorites = s.favoritesPlacement.showsInBar ? s.favorites : []
            content.badges = badges.badges
            content.flashing = flashing
            content.progress = player.progress
            content.activity = activity.samples
            content.status = status
            let uuid = bar.screen.displayUUID
            content.status.desktops = appsModel.desktops.desktops(onDisplay: uuid)
            content.status.currentDesktop = appsModel.desktops.currentSpace(onDisplay: uuid)
            bar.render(content, settings: s, palette: palette, primaryWidth: primaryWidth)
        }

        if s.keepWindowsClear && !s.autoHide {
            let areas = bars.filter(\.revealed).map {
                WindowAvoidance.BarArea(frame: $0.targetFrame, edge: s.edge, screen: $0.screen)
            }
            avoidance.enforce(apps: appsModel.apps, bars: areas, model: appsModel)
        }
    }

    /// Several processes of one app (same bundle ID) become one entry with all their windows.
    /// The active instance, else the oldest, represents the group.
    static func mergeInstances(_ apps: [AppInfo]) -> [AppInfo] {
        var result: [AppInfo] = []
        var index: [String: Int] = [:]
        for app in apps {
            guard !app.bundleID.isEmpty, let i = index[app.id] else {
                index[app.id] = result.count
                result.append(app)
                continue
            }
            let existing = result[i]
            var base = app.isActive || (!existing.isActive && app.launchDate < existing.launchDate) ? app : existing
            base.windows = existing.windows + app.windows
            base.isActive = existing.isActive || app.isActive
            result[i] = base
        }
        return result
    }

    private lazy var timeFormatter: DateFormatter = DateFormatter()
    private lazy var dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return f
    }()

    private func statusSnapshot() -> StatusSnapshot {
        var s = StatusSnapshot()
        let b = battery.info
        s.hasBattery = b.present
        s.batteryPercent = b.percent
        s.charging = b.charging
        s.pluggedIn = b.pluggedIn
        s.muted = sound.isMuted
        s.volume = sound.volume
        s.trashCount = trash.count
        s.trashFull = trash.isFull
        timeFormatter.locale = .autoupdatingCurrent
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = settings.showSeconds ? .medium : .short
        s.clockTime = timeFormatter.string(from: Date())
        s.clockDate = dateFormatter.string(from: Date())
        return s
    }

    private func startClock() {
        clockTimer?.invalidate()
        let interval: TimeInterval = settings.showSeconds ? 1 : 60
        let now = Date().timeIntervalSince1970
        let firstFire = Date(timeIntervalSince1970: (now / interval).rounded(.down) * interval + interval + 0.05)
        clockTimer = Timer(fire: firstFire, interval: interval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(clockTimer!, forMode: .common)
    }

    private func tick() {
        if !flashUntil.isEmpty { flashUntil = flashUntil.filter { $0.value > Date() } }
        scheduleRender()
    }

    // MARK: Badges and flashes

    private func badgesChanged() {
        if settings.flashOnNewBadge && badgesSeeded {
            for (id, label) in badges.badges {
                let count = Formatting.badgeCount(label) ?? 0
                let isActive = appsModel.apps.first { $0.bundleID == id }?.isActive ?? false
                if count > (lastBadgeCounts[id] ?? 0) && !isActive {
                    flashUntil[id] = Date().addingTimeInterval(4)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4.1) { [weak self] in self?.scheduleRender() }
                }
            }
        }
        lastBadgeCounts = badges.badges.mapValues { Formatting.badgeCount($0) ?? 0 }
        badgesSeeded = true
        scheduleRender()
    }

    private func clearFlashesForActiveApps(_ apps: [AppInfo]) {
        for app in apps where app.isActive { flashUntil[app.id] = nil }
    }

    // MARK: Hotkeys

    private func registerHotkeys() {
        Hotkeys.shared.unregisterAll()
        if settings.positionalHotkeys {
            let mods = Hotkeys.carbonModifiers([.control, .option])
            for (i, code) in Hotkeys.digitKeyCodes.enumerated() {
                Hotkeys.shared.register(HotkeySpec(keyCode: code, modifiers: mods)) { [weak self] in
                    self?.togglePosition(i)
                }
            }
        }
        if let spec = settings.toggleBarHotkey {
            Hotkeys.shared.register(spec) { [weak self] in self?.bars.forEach { $0.toggleConcealed() } }
        }
        if let spec = settings.showMenuHotkey {
            Hotkeys.shared.register(spec) { [weak self] in self?.showMainMenu() }
        }
    }

    private var homeBar: BarController? { bars.first { $0.isHome } ?? bars.first }

    private func togglePosition(_ index: Int) {
        guard let bar = homeBar, index < bar.tiles.count else { return }
        let tile = bar.tiles[index]
        switch tile.kind {
        case let .window(w):
            if tile.isActive { WindowActions.minimize(w) } else { WindowActions.raise(w, of: tile.app) }
        case .app, .group:
            if tile.app.isActive { WindowActions.hide(tile.app) } else { WindowActions.activate(tile.app) }
        }
    }

    private func showMainMenu() {
        guard let bar = homeBar else { return }
        if !bar.revealed { bar.reveal() }
        let anchor = bar.statusView(.menu) ?? bar.view
        popUp(MenuBuilder.mainMenu(host: self), from: anchor, edge: settings.edge)
    }

    // MARK: BarActionHandler

    private func windows(for tile: TileModel, in bar: BarController) -> [WindowInfo] {
        bar.content.entries.first { $0.app.id == tile.app.id }?.windows ?? tile.app.windows
    }

    func bar(_ bar: BarController, tile: TileModel, button: PointerButton, event: NSEvent, view: NSView) {
        hidePreviews()
        let target: ClickTarget
        switch tile.kind {
        case .app: target = .app(windowCount: 0, isActive: tile.app.isActive, isGrouped: false)
        case .group: target = .app(windowCount: tile.windowCount, isActive: tile.app.isActive, isGrouped: true)
        case .window: target = .window(isFocused: tile.isActive)
        }
        let policy = ClickPolicy(clickingActiveAppHidesIt: settings.clickingActiveAppHidesIt,
                                 groupClick: settings.groupClick)
        let action = ClickRouting.action(button: button, modifiers: Self.modifiers(event), target: target, policy: policy)
        let app = tile.app
        let window = tile.window
        switch action {
        case .activateApp: WindowActions.activate(app)
        case .hideApp: WindowActions.hide(app)
        case .raiseWindow:
            if let window = window ?? windows(for: tile, in: bar).first { WindowActions.raise(window, of: app) }
        case .minimizeWindow: if let window { WindowActions.minimize(window) }
        case .showGroupMenu: popUp(MenuBuilder.groupMenu(app: app, windows: windows(for: tile, in: bar)), from: view, edge: settings.edge)
        case .showInFinder: WindowActions.showInFinder(app, window: window)
        case .toggleHidden:
            if let window { WindowActions.toggleMinimized(window, of: app) } else { WindowActions.toggleHidden(app) }
        case .showOnly: WindowActions.showOnly(app)
        case .quitApp: WindowActions.quit(app)
        case .forceRelaunch: WindowActions.forceRelaunch(app)
        case .closeWindow: if let window { WindowActions.close(window) }
        case .contextMenu:
            popUp(MenuBuilder.tileMenu(host: self, app: app, windows: windows(for: tile, in: bar), window: window),
                  from: view, edge: settings.edge)
        case .toggleAutoHide: toggleAutoHide()
        case .none: break
        }
        appsModel.setNeedsRefresh()
    }

    static func modifiers(_ event: NSEvent) -> ClickModifiers {
        var m: ClickModifiers = []
        let f = event.modifierFlags
        if f.contains(.shift) { m.insert(.shift) }
        if f.contains(.control) { m.insert(.control) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.command) { m.insert(.command) }
        return m
    }

    func bar(_ bar: BarController, hoverTile tile: TileModel?, view: NSView?) {
        previewShowTimer?.invalidate()
        guard let tile, let view, settings.showPreviews else {
            schedulePreviewHide()
            return
        }
        previewHideTimer?.invalidate()
        let wins: [WindowInfo]
        switch tile.kind {
        case .app: wins = []
        case .group: wins = windows(for: tile, in: bar)
        case let .window(w): wins = [w]
        }
        guard !wins.isEmpty else { schedulePreviewHide(); return }
        let delay = previews.isVisible ? 0.05 : settings.previewDelay
        previewShowTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.previews.show(app: tile.app, windows: wins, anchor: view, edge: self.settings.edge,
                               palette: Theme.current(settings: self.settings, nowPlaying: self.player.artworkColor))
        }
    }

    private func schedulePreviewHide() {
        previewHideTimer?.invalidate()
        previewHideTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
            guard let self, !self.previews.containsMouse else { return }
            self.hidePreviews()
        }
    }

    private func hidePreviews() {
        previewShowTimer?.invalidate()
        previewHideTimer?.invalidate()
        previews.hide()
    }

    func bar(_ bar: BarController, springLoad tile: TileModel) {
        if let w = tile.window { WindowActions.raise(w, of: tile.app) } else { WindowActions.activate(tile.app) }
    }

    func bar(_ bar: BarController, dropFiles urls: [URL], onApp app: AppInfo) -> Bool {
        guard let url = app.bundleURL, !urls.isEmpty else { return false }
        WindowActions.launch(url, opening: urls)
        return true
    }

    func bar(_ bar: BarController, favoriteAt index: Int, button: PointerButton, event: NSEvent, view: NSView) {
        guard index < settings.favorites.count else { return }
        let path = settings.favorites[index]
        let url = URL(fileURLWithPath: path)
        if button == .right || event.modifierFlags.contains(.control) {
            popUp(MenuBuilder.favoriteMenu(host: self, path: path), from: view, edge: settings.edge)
            return
        }
        guard button == .left else { return }
        if event.modifierFlags.contains(.command) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        if values?.isDirectory == true && values?.isPackage != true {
            popUp(DirectoryMenu(url, foldersFirst: settings.foldersFirst), from: view, edge: settings.edge)
        } else if url.pathExtension == "app",
                  let running = appsModel.apps.first(where: { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }) {
            WindowActions.activate(running)
        } else if url.pathExtension == "app" {
            WindowActions.launch(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func bar(_ bar: BarController, dropFiles urls: [URL], onFavoriteAt index: Int) -> Bool {
        guard index < settings.favorites.count else { return false }
        WindowActions.launch(URL(fileURLWithPath: settings.favorites[index]), opening: urls)
        return true
    }

    func bar(_ bar: BarController, addFavorites paths: [String], at index: Int) {
        settingsStore.update { s in
            var list = s.favorites
            var i = min(max(index, 0), list.count)
            for path in paths {
                if let existing = list.firstIndex(of: path) {
                    list.remove(at: existing)
                    if existing < i { i -= 1 }
                }
                list.insert(path, at: i)
                i += 1
            }
            s.favorites = list
        }
    }

    func bar(_ bar: BarController, moveFavorite from: Int, to: Int) {
        settingsStore.update { s in
            guard from < s.favorites.count else { return }
            let item = s.favorites.remove(at: from)
            let dest = to > from ? to - 1 : to
            s.favorites.insert(item, at: min(max(dest, 0), s.favorites.count))
        }
    }

    func bar(_ bar: BarController, moveApp id: String, before: String?) {
        let displayed = bar.content.entries.map(\.app.id)
        settingsStore.update { s in
            s.manualOrder = Ordering.move(id, before: before, displayed: displayed, manual: s.manualOrder)
            s.appOrder = .manual
        }
    }

    func bar(_ bar: BarController, status kind: StatusKind, button: PointerButton, event: NSEvent, view: NSView) {
        hidePreviews()
        let edge = settings.edge
        switch kind {
        case .menu:
            popUp(button == .right ? MenuBuilder.barMenu(host: self, toggleAutoHide: { [weak self] in self?.toggleAutoHide() })
                                   : MenuBuilder.mainMenu(host: self), from: view, edge: edge)
        case .desktops:
            if button == .left && !event.modifierFlags.contains(.control) {
                guard let v = view as? StatusItemView,
                      let i = v.desktopIndex(at: v.convert(event.locationInWindow, from: nil)) else { break }
                let row = appsModel.desktops.desktops(onDisplay: bar.screen.displayUUID)
                if row.indices.contains(i) { DesktopSwitcher.switchTo(row[i], layout: appsModel.desktops, apps: appsModel.apps) }
            } else {
                let menu = NSMenu()
                menu.add(ActionItem("Mission Control") { DesktopSwitcher.openMissionControl() })
                menu.add(ActionItem("Desktop Shortcuts…") {
                    SystemInfo.openSettings("com.apple.Keyboard-Settings.extension")
                })
                popUp(menu, from: view, edge: edge)
            }
        case .devices: popUp(MenuBuilder.devicesMenu(devices), from: view, edge: edge)
        case .battery: popUp(MenuBuilder.batteryMenu(battery.info), from: view, edge: edge)
        case .sound:
            if button == .middle { sound.isMuted.toggle() } else { popUp(MenuBuilder.soundMenu(sound, devices: devices), from: view, edge: edge) }
        case .trash:
            if button == .left && !event.modifierFlags.contains(.control) { trash.open() } else {
                popUp(MenuBuilder.trashMenu(trash), from: view, edge: edge)
            }
        case .clock:
            calendar.orderOut(nil)
            if button == .left {
                CalendarApp.open()
            } else {
                let menu = NSMenu()
                menu.add(ActionItem("Open Calendar") { CalendarApp.open() })
                menu.add(ActionItem("Show Calendar") { [weak self] in self?.calendar.show(anchor: view, edge: edge) })
                menu.add(ActionItem("Date & Time Settings…") { SystemInfo.openSettings("com.apple.Date-Time-Settings.extension") })
                popUp(menu, from: view, edge: edge)
            }
        }
        scheduleRender()
    }

    func bar(_ bar: BarController, hoverStatus kind: StatusKind, hovering: Bool, view: NSView) {
        guard kind == .clock, settings.showCalendarOnHover else { return }
        calendarShowTimer?.invalidate()
        if hovering {
            calendarHideTimer?.invalidate()
            guard !calendar.isVisible else { return }
            calendarShowTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.calendar.show(anchor: view, edge: self.settings.edge)
            }
        } else {
            scheduleCalendarHide()
        }
    }

    private func scheduleCalendarHide() {
        calendarHideTimer?.invalidate()
        calendarHideTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            guard let self, !self.calendar.containsMouse else { return }
            if let clock = self.homeBar?.statusView(.clock), let w = clock.window,
               w.convertToScreen(clock.convert(clock.bounds, to: nil)).contains(NSEvent.mouseLocation) { return }
            self.calendar.orderOut(nil)
        }
    }

    func bar(_ bar: BarController, dropFiles urls: [URL], onStatus kind: StatusKind) -> Bool {
        guard kind == .trash, !urls.isEmpty else { return false }
        trash.moveToTrash(urls)
        return true
    }

    func bar(_ bar: BarController, backgroundClick button: PointerButton, event: NSEvent) {
        let action = ClickRouting.action(button: button, modifiers: Self.modifiers(event), target: .bar,
                                         policy: ClickPolicy(clickingActiveAppHidesIt: false, groupClick: .activate))
        switch action {
        case .toggleAutoHide: toggleAutoHide()
        case .contextMenu:
            let menu = MenuBuilder.barMenu(host: self, toggleAutoHide: { [weak self] in self?.toggleAutoHide() })
            NSMenu.popUpContextMenu(menu, with: event, for: bar.view)
        default: break
        }
    }

    private func toggleAutoHide() { settingsStore.update { $0.autoHide.toggle() } }

    func bar(_ bar: BarController, setRows rows: Int) { settingsStore.update { $0.rows = rows } }

    func bar(_ bar: BarController, setCustomSize value: Double) {
        settingsStore.update { $0.size = .custom; $0.customSize = value }
    }

    func barShouldStayRevealed(_ bar: BarController) -> Bool {
        previews.isVisible || calendar.isVisible || settingsWindow?.isVisible == true || welcomeWindow?.isVisible == true
    }

    // MARK: MenuHost

    func openSettingsWindow(pane: String?) {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 560),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "MacBar Settings"
            window.isReleasedWhenClosed = false
            window.contentViewController = SettingsHosting.make(store: settingsStore, coordinator: self)
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
        bars.forEach { if !$0.revealed { $0.reveal() } }
    }

    func showWelcome() {
        if welcomeWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 460),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Welcome to MacBar"
            window.isReleasedWhenClosed = false
            window.contentViewController = WelcomeHosting.make { [weak self] in
                self?.settingsStore.update { $0.didShowWelcome = true }
                self?.welcomeWindow?.close()
                self?.appsModel.setNeedsRefresh()
            }
            window.center()
            welcomeWindow = window
        }
        NSApp.activate()
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }

    func isFavorite(_ path: String) -> Bool { settings.favorites.contains(path) }

    func addFavorite(_ path: String) {
        settingsStore.update { if !$0.favorites.contains(path) { $0.favorites.append(path) } }
    }

    func removeFavorite(_ path: String) { settingsStore.update { $0.favorites.removeAll { $0 == path } } }

    func renameApp(_ app: AppInfo) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Rename \(app.name)"
        alert.informativeText = "Leave empty to use the app's own name."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = settings.renamedApps[app.bundleID] ?? ""
        field.placeholderString = app.name
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        settingsStore.update { $0.renamedApps[app.bundleID] = name.isEmpty ? nil : name }
    }

    func excludeApp(_ app: AppInfo) {
        guard !app.bundleID.isEmpty else { return }
        settingsStore.update { if !$0.excludedApps.contains(app.bundleID) { $0.excludedApps.append(app.bundleID) } }
    }
}
