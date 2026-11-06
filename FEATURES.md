# Feature map

Every planned MacBar feature, with its status.

- **Done**: implemented.
- **Approx**: implemented differently. The note says why.
- **Skipped**: left out on purpose.

UI behavior has not been tested on a device with Accessibility and Screen Recording granted. Unit tests cover the logic in `MacBarCore` only.

## Layout and position

| Feature | Status | Where / notes |
|---|---|---|
| Bottom, top, left, right edge | Done | `BarGeometry.frame`, Settings > General |
| Sizes: Automatic, Small, Medium, Large, Huge | Done | `TileMetrics.forSize`. Automatic picks Large when the primary screen is at least 1600 px wide |
| Continuous sizing | Done | Size "Custom" plus a slider, from Small to Huge |
| Resize with the mouse | Done | Drag the bar's inner edge. Sets Size to Custom |
| Up to 5 rows | Done | Option-drag the bar's inner edge, or set in Settings or the right-click menu |
| Center alignment | Done | "Center app tiles" |
| Pin start/end edges, or float when neither is pinned | Done | `pinStart` / `pinEnd` |
| Pinned-edge offsets of 0–100 pt (`pinTopOffset` etc.) | Done | Terminal keys, also in Settings |
| Bar stays visible while MacBar windows are open | Done | `barShouldStayRevealed` |
| Show only apps on the current Space | Done | Uses private SkyLight calls through `dlsym` |
| Bar changes animate | Done | Every change animates except live edge dragging |
| Superellipse (continuous) corners | Done | `cornerCurve = .continuous` when floating or offset |

## Apps and windows

| Feature | Status | Where / notes |
|---|---|---|
| Window grouping: Always, Never, Automatic | Done | `Grouping.groupedIDs`. Automatic groups the apps with the most windows first |
| Grouped tile click: 0 windows toggles the app, 1+ windows opens a list | Done | `ClickRouting`, `MenuBuilder.groupMenu` |
| Grouped-tile click: open the only window or list several (default), always list, or bring the app forward | Done | |
| Show app titles | Done | |
| Single-window apps show the app name (`singleWindowUsesTitle` overrides) | Done | |
| Window count on grouped tiles (`showWindowCount`) | Done | |
| `useAppIconForWindows` (otherwise the document icon) | Done | Uses `AXDocument` |
| Order: Launch, Alphabetical, Manual | Done | `Ordering`. Manual order is set by dragging tiles in the bar or rows in Settings > Apps |
| Per-app "Group Windows into One Tile" | Done | Context menu or Settings > Apps > Group. Several processes of the same app always merge into one entry |
| Exclude apps; exclude apps without windows | Done | Context menu > Exclude, Settings > Apps |
| Window lists grouped by Space | Done | `MenuBuilder.addWindowItems`, uses Space headers |
| Windows on other Spaces | Done (untested) | CGWindowList plus remote AX tokens, raised with `_SLPSSetFrontProcessWithOptions`. Not yet run with Accessibility granted |

## Previews

| Feature | Status | Where / notes |
|---|---|---|
| Live window previews on hover | Done | ScreenCaptureKit `SCScreenshotManager`, refreshed every second |
| Shift-click a preview to close the window | Done | Middle-click and the hover ✕ also close it |
| Preview on/off and delay | Done | Settings > Apps |

## Favorites

| Feature | Status | Where / notes |
|---|---|---|
| Favorites for apps, folders and files | Done | |
| Add from a tile's context menu, by dragging files or tiles onto the favorites area, or with the Finder service "Add to MacBar Favorites" | Done | `NSServices` in Info.plist |
| Separators in the favorites area | Done | |
| Show favorites in the bar, the MacBar menu, or both | Done | Settings > Favorites |
| Drop files onto an app tile or app favorite to open them with it | Done | Hovering with a file also spring-loads the app |
| Folder favorites open nested menus; ⌘-click shows the folder in Finder | Done | `DirectoryMenu` |
| Reorder favorites by dragging | Done | |

## Status, badges and activity

| Feature | Status | Where / notes |
|---|---|---|
| Badges, including Messages' unread count | Done | Read from the Dock's `AXStatusLabel`. Needs Dock.app running, which the hide-Dock trick keeps true |
| App flashes (attention requests) | Approx | No public signal reports an attention request. MacBar instead flashes a tile when its badge count goes up, until the app is activated or 4 s pass |
| Launching status (striped tile) | Done | `!isFinishedLaunching` |
| Unresponsive status (red tile) | Done | 3 AX timeouts in a row |
| Restorable status (blue tile) | Skipped | No public API reports it |
| Track progress for Music, Spotify and VLC | Done | AppleScript, needs Automation permission |
| Activity: hold a modifier to see CPU % and memory | Done | `proc_pid_rusage`. Modifier can be set; default is right Control |

## Menus

| Feature | Status | Where / notes |
|---|---|---|
| MacBar menu: account name, Computer (name, model, OS), Applications, System Settings panes, folders, custom items | Done | Panes are discovered from ExtensionKit bundles |
| Lock Screen, Sleep, Restart, Shut Down, Log Out (hold ⌥ to skip confirmation) | Done | |
| Force Quit… | Done | Opens the system Force Quit panel |
| Hide the MacBar menu button (`menuAbout`) | Done | |
| Custom menu button icon: preset, any SF Symbol, or an image file | Done | Settings > Status Items |
| Command assistant / MacBar Cloud | Skipped | You chose to skip it |

## Clock and calendar

| Feature | Status | Where / notes |
|---|---|---|
| Day, date and time in the Language & Region format | Done | |
| Calendar with a timepiece dial on hover | Done | `CalendarPanel` |
| Upcoming events above the calendar; dots on days with events | Done | EventKit, needs Calendar permission |
| Arrow keys change month (←→) and year (↑↓) | Done | Key-capable non-activating panel |
| Click the clock to open the default calendar app | Done | Handler for `webcal://` |
| Custom timepieces (folder with Timepiece.plist and PNGs) | Done | Plist keys: Name, Face, HourHand, MinuteHand, SecondHand, Size |

## Status items

| Feature | Status | Where / notes |
|---|---|---|
| Devices: external drives with one-click eject, Bluetooth devices, wired accessories with charge | Done | AirPods charge comes from `system_profiler`, cached for a minute |
| Battery: charge, charging state, health, cycle count | Done | IOPowerSources plus AppleSmartBattery |
| Sound: output and input switching, volume, mute (middle-click), headphone charge | Done | CoreAudio |
| Trash: open, empty (with confirmation), count, drop files to trash | Done | Count needs Full Disk Access. Without it, Finder is asked (Automation) only after you open the Trash menu |

## Multi-monitor

| Feature | Status | Where / notes |
|---|---|---|
| Main, primary, a specific screen, or all screens | Done | Default: all screens |
| Per-screen bars that show only that screen's windows | Done | |
| Mirror mode | Done | |
| Desktop (Spaces) switcher: numbered boxes per monitor, click to switch, right-click for Mission Control | Done | Uses the Mission Control shortcuts, so it can't create, remove or move between desktops |

## Appearance

| Feature | Status | Where / notes |
|---|---|---|
| Themes: System, Light, Dark, Platinum Neue, Now Playing, Custom | Done | Now Playing uses Music album art. Spotify and VLC fall back to System |
| Custom background, foreground, highlight and opacity | Done | |
| Developer mode (PID / WID) | Done | Shown in tooltips |
| Rename apps | Done | Context menu > Rename…, or Settings > Apps |
| Icon overrides in `~/Library/Application Support/MacBar/Icons` | Done | `<bundle id>.png`, `Folder*.png`, `TrashEmpty.png`, `TrashFull.png` |
| Localizations | Skipped | English only |

## Shortcuts and clicks

| Feature | Status | Where / notes |
|---|---|---|
| ⌃⌥1…0 toggles the tile in that position | Done | Carbon hotkeys, turned on in Settings |
| ⌘-click, ⌥-click, ⌥⌘-click, ⇧-click and ⇧⌘-click actions | Done | `ClickRouting` (unit-tested) |
| Middle-click a tile: quit the app or close the window | Done | |
| Middle-click the bar: toggle auto-hide | Done | |
| Custom global shortcuts: show/hide the bar, open the menu | Done | Recorder in Settings > Shortcuts |

## Hiding and the Dock

| Feature | Status | Where / notes |
|---|---|---|
| Keep windows clear of the bar | Done | Moves or shrinks overlapping windows via AX, since macOS doesn't let third-party apps reserve screen space. On by default; off while auto-hide is on |
| Auto-hide with a delay | Done | On by default. Revealed by moving the mouse to the screen edge |
| Dock and Taskbar presets | Done | `BarSettings.apply(_:)` (unit-tested) |
| Hide Apple's Dock | Done | Settings toggle using the `autohide-delay 1000` trick; turning it off restores the Dock |

## Platform

| Feature | Status | Where / notes |
|---|---|---|
| Permissions pane and welcome window | Done | |
| Launch at login | Done | `SMAppService` |
| Every setting exposed as a `defaults` key | Done | `defaults write com.marafa.macbar <key> …`, then relaunch |
| Licensing, trial, registration, App Store build | Skipped | |
