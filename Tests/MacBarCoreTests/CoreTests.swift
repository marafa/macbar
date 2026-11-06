import XCTest
import CoreGraphics
@testable import MacBarCore

final class SettingsTests: XCTestCase {
    func testAutoHideIsDefault() {
        XCTAssertTrue(BarSettings().autoHide)
    }

    func testFavoritesPlacement() {
        XCTAssertEqual(BarSettings().favoritesPlacement, .bar)
        XCTAssertFalse(FavoritesPlacement.menu.showsInBar)
        XCTAssertTrue(FavoritesPlacement.both.showsInBar && FavoritesPlacement.both.showsInMenu)
    }

    func testMenuIconDefaultsToGrid() {
        XCTAssertEqual(BarSettings().menuIcon, "circle.grid.2x2.fill")
    }

    func testBarIsOnAllScreensByDefault() {
        XCTAssertEqual(BarSettings().displayTarget, "all")
    }

    func testDefaultsAreTaskbarPreset() {
        XCTAssertTrue(BarSettings().matches(.taskbar))
        XCTAssertFalse(BarSettings().matches(.dock))
    }

    func testDockPreset() {
        var s = BarSettings()
        s.rows = 3
        s.apply(.dock)
        XCTAssertEqual(s.rows, 1)
        XCTAssertFalse(s.pinStart || s.pinEnd || s.showAppTitles || s.showClock || s.clickingActiveAppHidesIt)
        XCTAssertEqual(s.grouping, .always)
        XCTAssertTrue(s.showFavoriteSeparators)
        XCTAssertTrue(s.matches(.dock))
    }

    func testRoundTrip() {
        var s = BarSettings()
        s.edge = .left
        s.renamedApps = ["com.apple.Safari": "Web"]
        s.toggleBarHotkey = HotkeySpec(keyCode: 49, modifiers: 256)
        let decoded = SettingsCoding.decode(SettingsCoding.dictionary(from: s))
        XCTAssertEqual(decoded, s)
    }

    func testTerminalStyleValuesDecode() {
        // What `defaults write ... -int 8` / `-bool NO` store.
        let stored: [String: Any] = ["pinBottomOffset": NSNumber(value: 8), "menuAbout": NSNumber(value: false)]
        let s = SettingsCoding.decode(stored)
        XCTAssertEqual(s.pinBottomOffset, 8)
        XCTAssertFalse(s.menuAbout)
    }

    func testBadValueIsIgnoredPerKey() {
        let stored: [String: Any] = ["edge": "diagonal", "rows": NSNumber(value: 2), "bogus": Date()]
        let s = SettingsCoding.decode(stored)
        XCTAssertEqual(s.edge, .bottom)
        XCTAssertEqual(s.rows, 2)
    }

    func testNonJSONValueInKnownKeyDoesNotCrash() {
        let s = SettingsCoding.decode(["theme": Date(), "rows": NSNumber(value: 4)])
        XCTAssertEqual(s.theme, .system)
        XCTAssertEqual(s.rows, 4)
    }

    func testKeysCoverAllFields() {
        XCTAssertTrue(SettingsCoding.keys.contains("pinLeftOffset"))
        XCTAssertTrue(SettingsCoding.keys.contains("toggleBarHotkey"))
        XCTAssertEqual(Set(SettingsCoding.keys).count, SettingsCoding.keys.count)
    }
}

final class LayoutTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)

    func testAutomaticSize() {
        XCTAssertEqual(TileMetrics.forSize(.automatic, custom: 0, primaryScreenWidth: 1600), .large)
        XCTAssertEqual(TileMetrics.forSize(.automatic, custom: 0, primaryScreenWidth: 1440), .small)
        XCTAssertEqual(TileMetrics.forSize(.custom, custom: 0, primaryScreenWidth: 0), .small)
        XCTAssertEqual(TileMetrics.forSize(.custom, custom: 1, primaryScreenWidth: 0), .huge)
    }

    func testCustomValueRoundTrips() {
        XCTAssertEqual(TileMetrics.customValue(forRowThickness: 10), 0)
        XCTAssertEqual(TileMetrics.customValue(forRowThickness: 200), 1)
        let v = TileMetrics.customValue(forRowThickness: 47)
        XCTAssertEqual(TileMetrics.forSize(.custom, custom: v, primaryScreenWidth: 0).rowThickness, 47)
    }

    func testPinnedBottomSpansScreen() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .bottom, pinStart: true, pinEnd: true,
                                  offsets: EdgeOffsets(), contentLength: 300, thickness: 46)
        XCTAssertEqual(f, CGRect(x: 0, y: 0, width: 1728, height: 46))
    }

    func testFloatingIsCentered() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .bottom, pinStart: false, pinEnd: false,
                                  offsets: EdgeOffsets(), contentLength: 400, thickness: 46)
        XCTAssertEqual(f.midX, screen.midX, accuracy: 1)
        XCTAssertEqual(f.width, 400)
    }

    func testOffsetsApplyOnlyToPinnedEdges() {
        let offsets = EdgeOffsets(top: 10, right: 20, bottom: 8, left: 30)
        let pinned = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .bottom, pinStart: true, pinEnd: true,
                                       offsets: offsets, contentLength: 0, thickness: 46)
        XCTAssertEqual(pinned, CGRect(x: 30, y: 8, width: 1728 - 50, height: 46))
        let startOnly = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .bottom, pinStart: true, pinEnd: false,
                                          offsets: offsets, contentLength: 300, thickness: 46)
        XCTAssertEqual(startOnly.minX, 30)
        XCTAssertEqual(startOnly.width, 300)
    }

    func testTopBarSitsUnderMenuBar() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .top, pinStart: true, pinEnd: true,
                                  offsets: EdgeOffsets(), contentLength: 0, thickness: 30)
        XCTAssertEqual(f.maxY, 1117 - 33)
    }

    func testVerticalPinTop() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 33, edge: .right, pinStart: true, pinEnd: false,
                                  offsets: EdgeOffsets(), contentLength: 200, thickness: 46)
        XCTAssertEqual(f.maxY, 1117 - 33)
        XCTAssertEqual(f.maxX, 1728)
        XCTAssertEqual(f.height, 200)
    }

    func testContentLongerThanScreenIsClamped() {
        let f = BarGeometry.frame(screen: screen, menuBarInset: 0, edge: .bottom, pinStart: false, pinEnd: false,
                                  offsets: EdgeOffsets(), contentLength: 5000, thickness: 46)
        XCTAssertEqual(f.width, 1728)
    }
}

final class GroupingTests: XCTestCase {
    let items = [GroupCandidate(id: "a", windowCount: 1),
                 GroupCandidate(id: "b", windowCount: 4),
                 GroupCandidate(id: "c", windowCount: 0),
                 GroupCandidate(id: "d", windowCount: 3)]

    func testNeverAndAlways() {
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .never, capacity: 1), [])
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .always, capacity: 100), ["a", "b", "c", "d"])
    }

    func testAutomaticFits() {
        // 1 + 4 + 1 + 3 = 9 tiles
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .automatic, capacity: 9), [])
    }

    func testAutomaticGroupsLargestFirst() {
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .automatic, capacity: 8), ["b"])
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .automatic, capacity: 5), ["b", "d"])
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .automatic, capacity: 1), ["b", "d"])
    }

    func testForcedGroupingAlwaysAppliesAndFreesRoom() {
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .never, capacity: 100, forced: ["d"]), ["d"])
        // b counts as one tile: 1 + 1 + 1 + 3 = 6 fits.
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .automatic, capacity: 6, forced: ["b"]), ["b"])
        XCTAssertEqual(Grouping.groupedIDs(items, mode: .automatic, capacity: 9, forced: ["zz"]), [])
    }

    func testTileLengthShrinks() {
        XCTAssertEqual(Grouping.tileLength(count: 2, rows: 1, available: 1000, preferred: 200, minimum: 80), 200)
        XCTAssertEqual(Grouping.tileLength(count: 10, rows: 1, available: 1000, preferred: 200, minimum: 80), 100)
        XCTAssertEqual(Grouping.tileLength(count: 10, rows: 2, available: 1000, preferred: 200, minimum: 80), 200)
        XCTAssertEqual(Grouping.tileLength(count: 50, rows: 1, available: 1000, preferred: 200, minimum: 80), 80)
    }

    func testGridPositions() {
        XCTAssertEqual(Grouping.gridPosition(index: 0, count: 5, rows: 2).line, 0)
        XCTAssertEqual(Grouping.gridPosition(index: 2, count: 5, rows: 2).slot, 2)
        XCTAssertEqual(Grouping.gridPosition(index: 3, count: 5, rows: 2).line, 1)
        XCTAssertEqual(Grouping.gridPosition(index: 3, count: 5, rows: 2).slot, 0)
    }

    func testRowsFromDrag() {
        XCTAssertEqual(Grouping.rows(forDraggedThickness: 10, lineThickness: 46, padding: 4), 1)
        XCTAssertEqual(Grouping.rows(forDraggedThickness: 96, lineThickness: 46, padding: 4), 2)
        XCTAssertEqual(Grouping.rows(forDraggedThickness: 1000, lineThickness: 46, padding: 4), 5)
    }
}

struct Item: Orderable {
    let orderID: String, orderName: String, orderLaunchDate: Date, orderTieBreaker: Int
}

final class OrderingTests: XCTestCase {
    let items = [Item(orderID: "z", orderName: "Zed", orderLaunchDate: Date(timeIntervalSince1970: 1), orderTieBreaker: 1),
                 Item(orderID: "a", orderName: "apple", orderLaunchDate: Date(timeIntervalSince1970: 3), orderTieBreaker: 2),
                 Item(orderID: "m", orderName: "Mail", orderLaunchDate: Date(timeIntervalSince1970: 2), orderTieBreaker: 3)]

    func testLaunch() {
        XCTAssertEqual(Ordering.sort(items, by: .launch, manual: []).map(\.orderID), ["z", "m", "a"])
    }

    func testAlphabeticalIsCaseInsensitive() {
        XCTAssertEqual(Ordering.sort(items, by: .alphabetical, manual: []).map(\.orderID), ["a", "m", "z"])
    }

    func testManualPutsUnknownLast() {
        XCTAssertEqual(Ordering.sort(items, by: .manual, manual: ["a"]).map(\.orderID), ["a", "z", "m"])
    }

    func testMove() {
        XCTAssertEqual(Ordering.move("a", before: "z", displayed: ["z", "m", "a"], manual: []), ["a", "z", "m"])
        XCTAssertEqual(Ordering.move("z", before: nil, displayed: ["z", "m", "a"], manual: []), ["m", "a", "z"])
    }
}

final class ClickRoutingTests: XCTestCase {
    let taskbar = ClickPolicy(clickingActiveAppHidesIt: true, groupClick: .smart)
    let dock = ClickPolicy(clickingActiveAppHidesIt: false, groupClick: .activate)

    func route(_ b: PointerButton, _ m: ClickModifiers, _ t: ClickTarget, _ p: ClickPolicy? = nil) -> TileAction {
        ClickRouting.action(button: b, modifiers: m, target: t, policy: p ?? taskbar)
    }

    func testModifierTable() {
        let app = ClickTarget.app(windowCount: 2, isActive: false, isGrouped: true)
        XCTAssertEqual(route(.left, .command, app), .showInFinder)
        XCTAssertEqual(route(.left, .option, app), .toggleHidden)
        XCTAssertEqual(route(.left, [.option, .command], app), .showOnly)
        XCTAssertEqual(route(.left, .shift, app), .quitApp)
        XCTAssertEqual(route(.left, [.shift, .command], app), .forceRelaunch)
        XCTAssertEqual(route(.left, .control, app), .contextMenu)
        XCTAssertEqual(route(.right, [], app), .contextMenu)
    }

    func testMiddleClick() {
        XCTAssertEqual(route(.middle, [], .app(windowCount: 0, isActive: false, isGrouped: false)), .quitApp)
        XCTAssertEqual(route(.middle, [], .window(isFocused: false)), .closeWindow)
        XCTAssertEqual(route(.middle, [], .bar), .toggleAutoHide)
        XCTAssertEqual(route(.left, [], .bar), .none)
    }

    func testPlainClicks() {
        XCTAssertEqual(route(.left, [], .app(windowCount: 3, isActive: false, isGrouped: true)), .showGroupMenu)
        XCTAssertEqual(route(.left, [], .app(windowCount: 3, isActive: false, isGrouped: true), dock), .activateApp)
        XCTAssertEqual(route(.left, [], .app(windowCount: 0, isActive: true, isGrouped: false)), .hideApp)
        XCTAssertEqual(route(.left, [], .app(windowCount: 0, isActive: true, isGrouped: false), dock), .activateApp)
        XCTAssertEqual(route(.left, [], .window(isFocused: true)), .minimizeWindow)
        XCTAssertEqual(route(.left, [], .window(isFocused: true), dock), .raiseWindow)
        XCTAssertEqual(route(.left, [], .window(isFocused: false)), .raiseWindow)
    }

    func testGroupClick() {
        let one = ClickTarget.app(windowCount: 1, isActive: false, isGrouped: true)
        let many = ClickTarget.app(windowCount: 20, isActive: false, isGrouped: true)
        let list = ClickPolicy(clickingActiveAppHidesIt: true, groupClick: .list)
        XCTAssertEqual(route(.left, [], one), .raiseWindow)
        XCTAssertEqual(route(.left, [], many), .showGroupMenu)
        XCTAssertEqual(route(.left, [], .app(windowCount: 1, isActive: true, isGrouped: true)), .hideApp)
        XCTAssertEqual(route(.left, [], one, list), .showGroupMenu)
        XCTAssertEqual(route(.left, [], many, dock), .activateApp)
    }
}

final class ClockTests: XCTestCase {
    func testHandAngles() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let date = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 3, minute: 0, second: 30))!
        let a = HandAngles.at(date, calendar: cal)
        XCTAssertEqual(a.hour, .pi / 2, accuracy: 0.01)
        XCTAssertEqual(a.second, .pi, accuracy: 0.0001)
    }

    func testMonthGridRespectsFirstWeekday() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2 // Monday
        let nov = cal.date(from: DateComponents(year: 2026, month: 11, day: 15))!
        let grid = MonthGrid.containing(nov, calendar: cal, today: nov)
        XCTAssertEqual(grid.days.count, 42)
        // 1 Nov 2026 is a Sunday, so a Monday-first grid starts on 26 Oct.
        XCTAssertEqual(grid.days[0].day, 26)
        XCTAssertFalse(grid.days[0].inMonth)
        XCTAssertEqual(grid.days[6].day, 1)
        XCTAssertTrue(grid.days.contains { $0.isToday && $0.day == 15 })
        XCTAssertEqual(grid.weekdaySymbols.count, 7)
    }

    func testTimepiecePlist() throws {
        let plist: [String: Any] = ["Name": "Station", "Face": "face.png", "HourHand": "h.png", "Size": 120]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let spec = try TimepieceSpec.load(plist: data)
        XCTAssertEqual(spec.name, "Station")
        XCTAssertEqual(spec.hourHand, "h.png")
        XCTAssertNil(spec.secondHand)
        XCTAssertEqual(spec.size, 120)
    }
}

final class PaletteAndFormattingTests: XCTestCase {
    func testDominantColorPrefersSaturated() {
        // 3 red pixels, 1 white pixel.
        let px: [UInt8] = [250, 10, 10, 255, 250, 10, 10, 255, 250, 10, 10, 255, 255, 255, 255, 255]
        let c = Palettes.dominantColor(rgba: px, width: 2, height: 2)!
        XCTAssertGreaterThan(c.r, 0.9)
        XCTAssertLessThan(c.g, 0.1)
    }

    func testContrast() {
        XCTAssertLessThan(Palettes.contrastingForeground(for: RGBA(1, 1, 1)).r, 0.5)
        XCTAssertGreaterThan(Palettes.contrastingForeground(for: RGBA(0, 0, 0.2)).r, 0.5)
    }

    func testCustomThemeUsesOpacity() {
        var s = BarSettings()
        s.theme = .custom
        s.opacity = 0.01
        let p = Palettes.palette(for: s, darkAppearance: false, accent: RGBA(0, 0, 1), nowPlaying: nil)
        XCTAssertEqual(p.background.a, 0.05)
    }

    func testNowPlayingFallsBackToSystem() {
        var s = BarSettings()
        s.theme = .nowPlaying
        let p = Palettes.palette(for: s, darkAppearance: true, accent: RGBA(0, 0, 1), nowPlaying: nil)
        XCTAssertTrue(p.usesMaterial)
    }

    func testFormatting() {
        XCTAssertEqual(Formatting.cpu(3.14), "3.1%")
        XCTAssertEqual(Formatting.cpu(42.6), "43%")
        XCTAssertEqual(Formatting.memory(512 * 1_048_576), "512 MB")
        XCTAssertEqual(Formatting.memory(3 * 1_073_741_824 / 2), "1.5 GB")
        XCTAssertEqual(Formatting.badgeText(" 5 "), "5")
        XCTAssertEqual(Formatting.badgeText("12345"), "999+")
        XCTAssertNil(Formatting.badgeText(""))
        XCTAssertEqual(Formatting.badgeCount("12"), 12)
    }

    func testIconOverrideNames() {
        XCTAssertEqual(IconOverrides.fileName(forBundleID: "com.apple.AddressBook"), "com.apple.AddressBook.png")
        XCTAssertEqual(IconOverrides.fileName(forFolder: "/Users/me/Desktop/", home: "/Users/me"), "FolderDesktop.png")
        XCTAssertEqual(IconOverrides.fileName(forFolder: "/Applications", home: "/Users/me"), "FolderApplications.png")
        XCTAssertEqual(IconOverrides.fileName(forFolder: "/tmp/x", home: "/Users/me"), "Folder.png")
    }
}

final class DesktopTests: XCTestCase {
    let raw: [[String: Any]] = [
        ["Display Identifier": "A", "Current Space": ["id64": 5],
         "Spaces": [["id64": 1, "type": 0], ["id64": 9, "type": 4], ["id64": 5, "type": 0]]],
        ["Display Identifier": "B", "Current Space": ["id64": 7],
         "Spaces": [["id64": 7, "type": 0], ["id64": 8, "type": 0]]],
    ]

    func testParseSkipsFullScreenAndNumbersAcrossDisplays() {
        let layout = DesktopLayout(managedDisplaySpaces: raw)
        XCTAssertEqual(layout.desktops.map(\.id), [1, 5, 7, 8])
        XCTAssertEqual(layout.desktops.map(\.number), [1, 2, 3, 4])
        XCTAssertEqual(layout.desktops(onDisplay: "B").map(\.id), [7, 8])
        XCTAssertEqual(layout.currentSpace(onDisplay: "A"), 5)
    }

    func testSteps() {
        let layout = DesktopLayout(managedDisplaySpaces: raw)
        XCTAssertEqual(layout.steps(to: layout.desktops[0]), -1)
        XCTAssertEqual(layout.steps(to: layout.desktops[3]), 1)
        XCTAssertEqual(layout.steps(to: layout.desktops[2]), 0)
    }

    func testSingleDisplayEntryIsShared() {
        let layout = DesktopLayout(managedDisplaySpaces: [raw[1]])
        XCTAssertEqual(layout.desktops(onDisplay: "other").count, 2)
        XCTAssertEqual(layout.currentSpace(onDisplay: "other"), 7)
    }
}

