import AppKit
import ApplicationServices
import Combine
import MacBarCore

struct WindowInfo: Identifiable, Equatable {
    let id: CGWindowID
    let pid: pid_t
    var title: String
    /// CoreGraphics coordinates (origin top-left of the primary screen).
    var cgFrame: CGRect
    var isMinimized: Bool
    var isOnScreen: Bool
    var isFocused: Bool
    var spaces: [UInt64]
    var documentURL: URL?

    /// AppKit coordinates (origin bottom-left of the primary screen).
    var appKitFrame: CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: cgFrame.minX, y: primaryHeight - cgFrame.maxY, width: cgFrame.width, height: cgFrame.height)
    }
}

struct AppInfo: Identifiable, Equatable, Orderable {
    let pid: pid_t
    let bundleID: String
    let bundleURL: URL?
    let name: String
    let launchDate: Date
    var isActive: Bool
    var isHidden: Bool
    var isLaunching: Bool
    var isUnresponsive: Bool
    var windows: [WindowInfo]

    var id: String { bundleID.isEmpty ? "pid:\(pid)" : bundleID }
    var orderID: String { id }
    var orderName: String { name }
    var orderLaunchDate: Date { launchDate }
    var orderTieBreaker: Int { Int(pid) }

    var runningApplication: NSRunningApplication? { NSRunningApplication(processIdentifier: pid) }
}

/// Tracks regular apps and their windows. CGWindowList is the source of truth for which
/// windows exist (all Spaces, minimized, titles); AX supplies actions and focus.
final class AppsModel: ObservableObject {
    @Published private(set) var apps: [AppInfo] = []
    @Published private(set) var activeSpaces: Set<UInt64> = []
    @Published private(set) var desktops = DesktopLayout()

    private let queue = DispatchQueue(label: "com.marafa.macbar.apps", qos: .userInitiated)
    private let lock = NSLock()
    private var axWindows: [CGWindowID: AXUIElement] = [:]
    private var remoteCache: [pid_t: (known: Set<CGWindowID>, elements: [CGWindowID: AXUIElement])] = [:]
    private var firstSeen: [CGWindowID: Int] = [:]
    /// Last windows seen per app; a hidden app's windows leave the window list.
    private var lastWindows: [pid_t: [WindowInfo]] = [:]
    private var seenCounter = 0
    private var unresponsiveStrikes: [pid_t: Int] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var timer: Timer?
    private var pending = false
    private var inFlight = false
    private var workspaceTokens: [NSObjectProtocol] = []

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.willLaunchApplicationNotification,
        ]
        for name in names {
            workspaceTokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                if name == NSWorkspace.didTerminateApplicationNotification,
                   let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    self?.observers[app.processIdentifier] = nil
                }
                self?.setNeedsRefresh()
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.setNeedsRefresh() }
        setNeedsRefresh()
    }

    func axElement(for window: CGWindowID) -> AXUIElement? {
        lock.lock(); defer { lock.unlock() }
        return axWindows[window]
    }

    func app(pid: pid_t) -> AppInfo? { apps.first { $0.pid == pid } }

    func setNeedsRefresh() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            self.pending = false
            self.refresh()
        }
    }

    private func refresh() {
        guard !inFlight else { pending = false; setNeedsRefresh(); return }
        inFlight = true
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid()
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let screens = NSScreen.screens.compactMap { $0.displayUUID }
        for app in running where observers[app.processIdentifier] == nil && app.isFinishedLaunching {
            installObserver(pid: app.processIdentifier)
        }

        struct AppSeed {
            let pid: pid_t, bundleID: String, bundleURL: URL?, name: String, launchDate: Date
            let isActive: Bool, isHidden: Bool, isLaunching: Bool
        }
        let seeds = running.map {
            AppSeed(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier ?? "", bundleURL: $0.bundleURL,
                    name: $0.localizedName ?? $0.bundleURL?.deletingPathExtension().lastPathComponent ?? "?",
                    launchDate: $0.launchDate ?? .distantPast, isActive: $0.processIdentifier == frontPID,
                    isHidden: $0.isHidden, isLaunching: !$0.isFinishedLaunching)
        }

        queue.async { [weak self] in
            guard let self else { return }
            let pids = Set(seeds.map(\.pid))
            let cgWindows = Self.cgWindows(pids: pids)
            var elements: [CGWindowID: AXUIElement] = [:]
            var focused: CGWindowID?
            var unresponsive = Set<pid_t>()
            var active = Set<UInt64>()
            for uuid in screens { if let s = Private.currentSpace(displayUUID: uuid) { active.insert(s) } }
            let desktops = Private.desktopLayout()

            for seed in seeds where !seed.isLaunching {
                let appElement = AXUIElement.app(seed.pid)
                appElement.setTimeout(0.25)
                if appElement.probe(kAXRoleAttribute) == .cannotComplete {
                    let strikes = (self.unresponsiveStrikes[seed.pid] ?? 0) + 1
                    self.unresponsiveStrikes[seed.pid] = strikes
                    if strikes >= 3 { unresponsive.insert(seed.pid) }
                    continue
                }
                self.unresponsiveStrikes[seed.pid] = 0
                for window in appElement.windows {
                    if let wid = window.windowID { elements[wid] = window }
                }
                if seed.isActive, let fw: AXUIElement = appElement.attribute(kAXFocusedWindowAttribute) {
                    focused = fw.windowID
                }
                // Windows on other Spaces have no element in kAXWindows.
                let mine = Set(cgWindows.filter { $0.pid == seed.pid }.map(\.id))
                let missing = mine.subtracting(elements.keys)
                if !missing.isEmpty {
                    var cache = self.remoteCache[seed.pid] ?? (known: [], elements: [:])
                    if !missing.isSubset(of: cache.known) {
                        cache.elements = Private.remoteWindowElements(pid: seed.pid)
                        cache.known = mine
                        self.remoteCache[seed.pid] = cache
                    }
                    for (wid, el) in cache.elements where missing.contains(wid) { elements[wid] = el }
                }
            }

            var windowsByPid: [pid_t: [WindowInfo]] = [:]
            let axTrusted = AXIsProcessTrusted()
            for raw in cgWindows {
                let element = elements[raw.id]
                let subrole = element?.subrole
                let spaces = Private.spaces(for: raw.id)
                let isStandard = subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
                // Without AX, keep only windows on another Space that look like real windows;
                // AX already reports every real window on the current Space.
                // Without an AX element, keep windows that belong to a Space and look like real
                // windows: titled, or big enough (Chrome alone keeps ~200 small helper windows).
                // With AX working, current-Space windows always have elements, so only other
                // Spaces need this; without AX it applies everywhere.
                let looksReal = raw.title.isEmpty
                    ? raw.frame.width >= 200 && raw.frame.height >= 150
                    : raw.frame.width >= 100 && raw.frame.height >= 60
                let plausible = element == nil && !spaces.isEmpty && looksReal
                    && (!axTrusted || active.isDisjoint(with: spaces))
                guard isStandard || plausible else { continue }
                if self.firstSeen[raw.id] == nil { self.seenCounter += 1; self.firstSeen[raw.id] = self.seenCounter }
                var title = raw.title
                if title.isEmpty, let t = element?.title { title = t }
                windowsByPid[raw.pid, default: []].append(WindowInfo(
                    id: raw.id, pid: raw.pid, title: title, cgFrame: raw.frame,
                    isMinimized: element?.isMinimized ?? false, isOnScreen: raw.onScreen,
                    isFocused: raw.id == focused, spaces: spaces, documentURL: element?.documentURL))
            }

            let liveIDs = Set(cgWindows.map(\.id))
            self.firstSeen = self.firstSeen.filter { liveIDs.contains($0.key) }
            self.remoteCache = self.remoteCache.filter { pids.contains($0.key) }
            self.lastWindows = self.lastWindows.filter { pids.contains($0.key) }

            let apps = seeds.map { seed -> AppInfo in
                var windows = (windowsByPid[seed.pid] ?? []).sorted {
                    (self.firstSeen[$0.id] ?? 0) < (self.firstSeen[$1.id] ?? 0)
                }
                if seed.isHidden && windows.isEmpty, let last = self.lastWindows[seed.pid] {
                    windows = last.map {
                        var w = $0; w.isOnScreen = false; w.isFocused = false; return w
                    }
                } else {
                    self.lastWindows[seed.pid] = windows
                }
                return AppInfo(pid: seed.pid, bundleID: seed.bundleID, bundleURL: seed.bundleURL, name: seed.name,
                               launchDate: seed.launchDate, isActive: seed.isActive, isHidden: seed.isHidden,
                               isLaunching: seed.isLaunching, isUnresponsive: unresponsive.contains(seed.pid),
                               windows: windows)
            }

            self.lock.lock()
            self.axWindows = elements
            self.lock.unlock()

            DispatchQueue.main.async {
                self.inFlight = false
                if self.apps != apps { self.apps = apps }
                if self.activeSpaces != active { self.activeSpaces = active }
                if self.desktops != desktops { self.desktops = desktops }
            }
        }
    }

    private struct RawWindow { let id: CGWindowID; let pid: pid_t; let title: String; let frame: CGRect; let onScreen: Bool }

    private static func cgWindows(pids: Set<pid_t>) -> [RawWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 40, bounds.height >= 40
            else { return nil }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0 { return nil }
            return RawWindow(id: id, pid: pid, title: info[kCGWindowName as String] as? String ?? "",
                             frame: bounds, onScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false)
        }
    }

    private func installObserver(pid: pid_t) {
        var observer: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            Unmanaged<AppsModel>.fromOpaque(refcon).takeUnretainedValue().setNeedsRefresh()
        }
        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return }
        let element = AXUIElement.app(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for note in [kAXWindowCreatedNotification, kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
                     kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification, kAXFocusedWindowChangedNotification,
                     kAXWindowMovedNotification] {
            AXObserverAddNotification(observer, element, note as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var displayUUID: String? {
        guard let id = displayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    var menuBarInset: CGFloat { max(frame.maxY - visibleFrame.maxY, 0) }
}
