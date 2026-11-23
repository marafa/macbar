import Foundation
import Testing
import CoreGraphics
@testable import MacBarCore

@Suite struct SettingsTests {
    @Test func autoHideIsDefault() {
        #expect(BarSettings().autoHide)
    }

    @Test func favoritesPlacement() {
        #expect(BarSettings().favoritesPlacement == .bar)
        #expect(!(FavoritesPlacement.menu.showsInBar))
        #expect(FavoritesPlacement.both.showsInBar && FavoritesPlacement.both.showsInMenu)
    }

    @Test func menuIconDefaultsToGrid() {
        #expect(BarSettings().menuIcon == "circle.grid.2x2.fill")
    }

    @Test func barIsOnAllScreensByDefault() {
        #expect(BarSettings().displayTarget == "all")
    }

    @Test func defaultsAreTaskbarPreset() {
        #expect(BarSettings().matches(.taskbar))
        #expect(!(BarSettings().matches(.dock)))
    }

    @Test func dockPreset() {
        var s = BarSettings()
        s.rows = 3
        s.apply(.dock)
        #expect(s.rows == 1)
        #expect(!(s.pinStart || s.pinEnd || s.showAppTitles || s.showClock || s.clickingActiveAppHidesIt))
        #expect(s.grouping == .always)
        #expect(s.showFavoriteSeparators)
        #expect(s.matches(.dock))
    }

    @Test func roundTrip() {
        var s = BarSettings()
        s.edge = .left
        s.renamedApps = ["com.apple.Safari": "Web"]
        s.toggleBarHotkey = HotkeySpec(keyCode: 49, modifiers: 256)
        let decoded = SettingsCoding.decode(SettingsCoding.dictionary(from: s))
        #expect(decoded == s)
    }

    @Test func terminalStyleValuesDecode() {
        // What `defaults write ... -int 8` / `-bool NO` store.
        let stored: [String: Any] = ["pinBottomOffset": NSNumber(value: 8), "menuAbout": NSNumber(value: false)]
        let s = SettingsCoding.decode(stored)
        #expect(s.pinBottomOffset == 8)
        #expect(!(s.menuAbout))
    }

    @Test func badValueIsIgnoredPerKey() {
        let stored: [String: Any] = ["edge": "diagonal", "rows": NSNumber(value: 2), "bogus": Date()]
        let s = SettingsCoding.decode(stored)
        #expect(s.edge == .bottom)
        #expect(s.rows == 2)
    }

    @Test func nonJSONValueInKnownKeyDoesNotCrash() {
        let s = SettingsCoding.decode(["theme": Date(), "rows": NSNumber(value: 4)])
        #expect(s.theme == .system)
        #expect(s.rows == 4)
    }

    @Test func keysCoverAllFields() {
        #expect(SettingsCoding.keys.contains("pinLeftOffset"))
        #expect(SettingsCoding.keys.contains("toggleBarHotkey"))
        #expect(Set(SettingsCoding.keys).count == SettingsCoding.keys.count)
    }
}

@Suite struct LayoutTests {
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)

    @Test func automaticSize() {
        #expect(TileMetrics.forSize(.automatic, custom: 0, primaryScreenWidth: 1600) == .large)
        #expect(TileMetrics.forSize(.automatic, custom: 0, primaryScreenWidth: 1440) == .small)
        #expect(TileMetrics.forSize(.custom, custom: 0, primaryScreenWidth: 0) == .small)
        #expect(TileMetrics.forSize(.custom, custom: 1, primaryScreenWidth: 0) == .huge)
    }

    @Test func customValueRoundTrips() {
        #expect(TileMetrics.customValue(forRowThickness: 10) == 0)
        #expect(TileMetrics.customValue(forRowThickness: 200) == 1)
        let v = TileMetrics.customValue(forRowThickness: 47)
        #expect(TileMetrics.forSize(.custom, custom: v, primaryScreenWidth: 0).rowThickness == 47)
    }

    @Test func pinnedBottomSpansScreen() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .bottom, pinStart: true, pinEnd: true,
                                  offsets: EdgeOffsets(), contentLength: 300, thickness: 46)
        #expect(f == CGRect(x: 0, y: 0, width: 1728, height: 46))
    }

    @Test func floatingIsCentered() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .bottom, pinStart: false, pinEnd: false,
                                  offsets: EdgeOffsets(), contentLength: 400, thickness: 46)
        #expect(abs((f.midX) - (screen.midX)) <= 1)
        #expect(f.width == 400)
    }

    @Test func offsetsApplyOnlyToPinnedEdges() {
        let offsets = EdgeOffsets(top: 10, right: 20, bottom: 8, left: 30)
        let pinned = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .bottom, pinStart: true, pinEnd: true,
                                       offsets: offsets, contentLength: 0, thickness: 46)
        #expect(pinned == CGRect(x: 30, y: 8, width: 1728 - 50, height: 46))
        let startOnly = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .bottom, pinStart: true, pinEnd: false,
                                          offsets: offsets, contentLength: 300, thickness: 46)
        #expect(startOnly.minX == 30)
        #expect(startOnly.width == 300)
    }

    @Test func topBarSitsUnderMenuBar() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .top, pinStart: true, pinEnd: true,
                                  offsets: EdgeOffsets(), contentLength: 0, thickness: 30)
        #expect(f.maxY == CGFloat(1117 - 33))
    }

    @Test func verticalPinTop() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .right, pinStart: true, pinEnd: false,
                                  offsets: EdgeOffsets(), contentLength: 200, thickness: 46)
        #expect(f.maxY == CGFloat(1117 - 33))
        #expect(f.maxX == 1728)
        #expect(f.height == 200)
    }

    @Test func contentLongerThanScreenIsClamped() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 0, edge: .bottom, pinStart: false, pinEnd: false,
                                  offsets: EdgeOffsets(), contentLength: 5000, thickness: 46)
        #expect(f.width == 1728)
    }
}

@Suite struct GroupingTests {
    let items = [GroupCandidate(id: "a", windowCount: 1),
                 GroupCandidate(id: "b", windowCount: 4),
                 GroupCandidate(id: "c", windowCount: 0),
                 GroupCandidate(id: "d", windowCount: 3)]

    @Test func neverAndAlways() {
        #expect(Grouping.groupedIDs(items, mode: .never, capacity: 1) == [])
        #expect(Grouping.groupedIDs(items, mode: .always, capacity: 100) == ["a", "b", "c", "d"])
    }

    @Test func automaticFits() {
        // 1 + 4 + 1 + 3 = 9 tiles
        #expect(Grouping.groupedIDs(items, mode: .automatic, capacity: 9) == [])
    }

    @Test func automaticGroupsLargestFirst() {
        #expect(Grouping.groupedIDs(items, mode: .automatic, capacity: 8) == ["b"])
        #expect(Grouping.groupedIDs(items, mode: .automatic, capacity: 5) == ["b", "d"])
        #expect(Grouping.groupedIDs(items, mode: .automatic, capacity: 1) == ["b", "d"])
    }

    @Test func forcedGroupingAlwaysAppliesAndFreesRoom() {
        #expect(Grouping.groupedIDs(items, mode: .never, capacity: 100, forced: ["d"]) == ["d"])
        // b counts as one tile: 1 + 1 + 1 + 3 = 6 fits.
        #expect(Grouping.groupedIDs(items, mode: .automatic, capacity: 6, forced: ["b"]) == ["b"])
        #expect(Grouping.groupedIDs(items, mode: .automatic, capacity: 9, forced: ["zz"]) == [])
    }

    @Test func tileLengthShrinks() {
        #expect(Grouping.tileLength(count: 2, rows: 1, available: 1000, preferred: 200, minimum: 80) == 200)
        #expect(Grouping.tileLength(count: 10, rows: 1, available: 1000, preferred: 200, minimum: 80) == 100)
        #expect(Grouping.tileLength(count: 10, rows: 2, available: 1000, preferred: 200, minimum: 80) == 200)
        #expect(Grouping.tileLength(count: 50, rows: 1, available: 1000, preferred: 200, minimum: 80) == 80)
    }

    @Test func gridPositions() {
        #expect(Grouping.gridPosition(index: 0, count: 5, rows: 2).line == 0)
        #expect(Grouping.gridPosition(index: 2, count: 5, rows: 2).slot == 2)
        #expect(Grouping.gridPosition(index: 3, count: 5, rows: 2).line == 1)
        #expect(Grouping.gridPosition(index: 3, count: 5, rows: 2).slot == 0)
    }

    @Test func rowsFromDrag() {
        #expect(Grouping.rows(forDraggedThickness: 10, lineThickness: 46, padding: 4) == 1)
        #expect(Grouping.rows(forDraggedThickness: 96, lineThickness: 46, padding: 4) == 2)
        #expect(Grouping.rows(forDraggedThickness: 1000, lineThickness: 46, padding: 4) == 5)
    }
}

struct Item: Orderable {
    let orderID: String, orderName: String, orderLaunchDate: Date, orderTieBreaker: Int
}

@Suite struct OrderingTests {
    let items = [Item(orderID: "z", orderName: "Zed", orderLaunchDate: Date(timeIntervalSince1970: 1), orderTieBreaker: 1),
                 Item(orderID: "a", orderName: "apple", orderLaunchDate: Date(timeIntervalSince1970: 3), orderTieBreaker: 2),
                 Item(orderID: "m", orderName: "Mail", orderLaunchDate: Date(timeIntervalSince1970: 2), orderTieBreaker: 3)]

    @Test func launch() {
        #expect(Ordering.sort(items, by: .launch, manual: []).map(\.orderID) == ["z", "m", "a"])
    }

    @Test func alphabeticalIsCaseInsensitive() {
        #expect(Ordering.sort(items, by: .alphabetical, manual: []).map(\.orderID) == ["a", "m", "z"])
    }

    @Test func manualPutsUnknownLast() {
        #expect(Ordering.sort(items, by: .manual, manual: ["a"]).map(\.orderID) == ["a", "z", "m"])
    }

    @Test func move() {
        #expect(Ordering.move("a", before: "z", displayed: ["z", "m", "a"], manual: []) == ["a", "z", "m"])
        #expect(Ordering.move("z", before: nil, displayed: ["z", "m", "a"], manual: []) == ["m", "a", "z"])
    }
}

@Suite struct ClickRoutingTests {
    let taskbar = ClickPolicy(clickingActiveAppHidesIt: true, groupClick: .smart)
    let dock = ClickPolicy(clickingActiveAppHidesIt: false, groupClick: .activate)

    func route(_ b: PointerButton, _ m: ClickModifiers, _ t: ClickTarget, _ p: ClickPolicy? = nil) -> TileAction {
        ClickRouting.action(button: b, modifiers: m, target: t, policy: p ?? taskbar)
    }

    @Test func modifierTable() {
        let app = ClickTarget.app(windowCount: 2, isActive: false, isGrouped: true)
        #expect(route(.left, .command, app) == .showInFinder)
        #expect(route(.left, .option, app) == .toggleHidden)
        #expect(route(.left, [.option, .command], app) == .showOnly)
        #expect(route(.left, .shift, app) == .quitApp)
        #expect(route(.left, [.shift, .command], app) == .forceRelaunch)
        #expect(route(.left, .control, app) == .contextMenu)
        #expect(route(.right, [], app) == .contextMenu)
    }

    @Test func middleClick() {
        #expect(route(.middle, [], .app(windowCount: 0, isActive: false, isGrouped: false)) == .quitApp)
        #expect(route(.middle, [], .window(isFocused: false)) == .closeWindow)
        #expect(route(.middle, [], .bar) == .toggleAutoHide)
        #expect(route(.left, [], .bar) == .none)
    }

    @Test func plainClicks() {
        #expect(route(.left, [], .app(windowCount: 3, isActive: false, isGrouped: true)) == .showGroupMenu)
        #expect(route(.left, [], .app(windowCount: 3, isActive: false, isGrouped: true), dock) == .activateApp)
        #expect(route(.left, [], .app(windowCount: 0, isActive: true, isGrouped: false)) == .hideApp)
        #expect(route(.left, [], .app(windowCount: 0, isActive: true, isGrouped: false), dock) == .activateApp)
        #expect(route(.left, [], .window(isFocused: true)) == .minimizeWindow)
        #expect(route(.left, [], .window(isFocused: true), dock) == .raiseWindow)
        #expect(route(.left, [], .window(isFocused: false)) == .raiseWindow)
    }

    @Test func groupClick() {
        let one = ClickTarget.app(windowCount: 1, isActive: false, isGrouped: true)
        let many = ClickTarget.app(windowCount: 20, isActive: false, isGrouped: true)
        let list = ClickPolicy(clickingActiveAppHidesIt: true, groupClick: .list)
        #expect(route(.left, [], one) == .raiseWindow)
        #expect(route(.left, [], many) == .showGroupMenu)
        #expect(route(.left, [], .app(windowCount: 1, isActive: true, isGrouped: true)) == .hideApp)
        #expect(route(.left, [], one, list) == .showGroupMenu)
        #expect(route(.left, [], many, dock) == .activateApp)
    }
}

@Suite struct ClockTests {
    @Test func handAngles() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let date = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 3, minute: 0, second: 30))!
        let a = HandAngles.at(date, calendar: cal)
        #expect(abs((a.hour) - (.pi / 2)) <= 0.01)
        #expect(abs((a.second) - (.pi)) <= 0.0001)
    }

    @Test func monthGridRespectsFirstWeekday() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2 // Monday
        let nov = cal.date(from: DateComponents(year: 2026, month: 11, day: 15))!
        let grid = MonthGrid.containing(nov, calendar: cal, today: nov)
        #expect(grid.days.count == 42)
        // 1 Nov 2026 is a Sunday, so a Monday-first grid starts on 26 Oct.
        #expect(grid.days[0].day == 26)
        #expect(!(grid.days[0].inMonth))
        #expect(grid.days[6].day == 1)
        #expect(grid.days.contains { $0.isToday && $0.day == 15 })
        #expect(grid.weekdaySymbols.count == 7)
    }

    @Test func timepiecePlist() throws {
        let plist: [String: Any] = ["Name": "Station", "Face": "face.png", "HourHand": "h.png", "Size": 120]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let spec = try TimepieceSpec.load(plist: data)
        #expect(spec.name == "Station")
        #expect(spec.hourHand == "h.png")
        #expect(spec.secondHand == nil)
        #expect(spec.size == 120)
    }
}

@Suite struct PaletteAndFormattingTests {
    @Test func dominantColorPrefersSaturated() {
        // 3 red pixels, 1 white pixel.
        let px: [UInt8] = [250, 10, 10, 255, 250, 10, 10, 255, 250, 10, 10, 255, 255, 255, 255, 255]
        let c = Palettes.dominantColor(rgba: px, width: 2, height: 2)!
        #expect(c.r > 0.9)
        #expect(c.g < 0.1)
    }

    @Test func contrast() {
        #expect(Palettes.contrastingForeground(for: RGBA(1, 1, 1)).r < 0.5)
        #expect(Palettes.contrastingForeground(for: RGBA(0, 0, 0.2)).r > 0.5)
    }

    @Test func customThemeUsesOpacity() {
        var s = BarSettings()
        s.theme = .custom
        s.opacity = 0.01
        let p = Palettes.palette(for: s, darkAppearance: false, accent: RGBA(0, 0, 1), nowPlaying: nil)
        #expect(p.background.a == 0.05)
    }

    @Test func nowPlayingFallsBackToSystem() {
        var s = BarSettings()
        s.theme = .nowPlaying
        let p = Palettes.palette(for: s, darkAppearance: true, accent: RGBA(0, 0, 1), nowPlaying: nil)
        #expect(p.usesMaterial)
    }

    @Test func formatting() {
        #expect(Formatting.cpu(3.14) == "3.1%")
        #expect(Formatting.cpu(42.6) == "43%")
        #expect(Formatting.memory(512 * 1_048_576) == "512 MB")
        #expect(Formatting.memory(3 * 1_073_741_824 / 2) == "1.5 GB")
        #expect(Formatting.badgeText(" 5 ") == "5")
        #expect(Formatting.badgeText("12345") == "999+")
        #expect(Formatting.badgeText("") == nil)
        #expect(Formatting.badgeCount("12") == 12)
    }

    @Test func iconOverrideNames() {
        #expect(IconOverrides.fileName(forBundleID: "com.apple.AddressBook") == "com.apple.AddressBook.png")
        #expect(IconOverrides.fileName(forFolder: "/Users/me/Desktop/", home: "/Users/me") == "FolderDesktop.png")
        #expect(IconOverrides.fileName(forFolder: "/Applications", home: "/Users/me") == "FolderApplications.png")
        #expect(IconOverrides.fileName(forFolder: "/tmp/x", home: "/Users/me") == "Folder.png")
    }
}

@Suite struct DesktopTests {
    let raw: [[String: Any]] = [
        ["Display Identifier": "A", "Current Space": ["id64": 5],
         "Spaces": [["id64": 1, "type": 0], ["id64": 9, "type": 4], ["id64": 5, "type": 0]]],
        ["Display Identifier": "B", "Current Space": ["id64": 7],
         "Spaces": [["id64": 7, "type": 0], ["id64": 8, "type": 0]]],
    ]

    @Test func parseSkipsFullScreenAndNumbersAcrossDisplays() {
        let layout = DesktopLayout(managedDisplaySpaces: raw)
        #expect(layout.desktops.map(\.id) == [1, 5, 7, 8])
        #expect(layout.desktops.map(\.number) == [1, 2, 3, 4])
        #expect(layout.desktops(onDisplay: "B").map(\.id) == [7, 8])
        #expect(layout.currentSpace(onDisplay: "A") == 5)
    }

    @Test func steps() {
        let layout = DesktopLayout(managedDisplaySpaces: raw)
        #expect(layout.steps(to: layout.desktops[0]) == -1)
        #expect(layout.steps(to: layout.desktops[3]) == 1)
        #expect(layout.steps(to: layout.desktops[2]) == 0)
    }

    @Test func singleDisplayEntryIsShared() {
        let layout = DesktopLayout(managedDisplaySpaces: [raw[1]])
        #expect(layout.desktops(onDisplay: "other").count == 2)
        #expect(layout.currentSpace(onDisplay: "other") == 7)
    }
}


@Suite struct WindowFilterTests {
    private func keeps(_ element: WindowFilter.Element, standard: Bool = true, minimized: Bool = false,
                       title: String = "", size: CGSize = CGSize(width: 800, height: 600),
                       spaces: [UInt64]? = [2], trusted: Bool = true) -> Bool {
        WindowFilter.keeps(element: element, isStandard: standard, isMinimized: minimized, title: title,
                           size: size, spaces: spaces, activeSpaces: [1], axTrusted: trusted)
    }

    @Test func orderedOutRemoteWindowIsDropped() {
        #expect(!(keeps(.remote, spaces: [])))
    }

    @Test func minimizedRemoteWindowIsKept() {
        #expect(keeps(.remote, minimized: true, spaces: []))
    }

    @Test func remoteWindowOnAnotherSpaceIsKept() {
        #expect(keeps(.remote, spaces: [2]))
        #expect(keeps(.remote, spaces: nil))
    }

    @Test func listedWindowIsKeptByRole() {
        #expect(keeps(.listed, spaces: [1]))
        #expect(!(keeps(.listed, standard: false, spaces: [1])))
    }

    @Test func windowWithoutElement() {
        #expect(keeps(.none, spaces: [2]))
        #expect(!(keeps(.none, spaces: [1])))
        #expect(keeps(.none, spaces: [1], trusted: false))
        #expect(!(keeps(.none, spaces: [])))
        #expect(!(keeps(.none, size: CGSize(width: 150, height: 100), spaces: [2])))
        #expect(keeps(.none, title: "Doc", size: CGSize(width: 150, height: 100), spaces: [2]))
    }
}
