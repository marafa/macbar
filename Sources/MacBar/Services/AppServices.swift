import AppKit
import ApplicationServices
import Darwin
import MacBarCore

/// Reads badge labels from Apple's Dock through Accessibility (AXStatusLabel).
/// Works while Dock.app is running, which the hide-the-Dock trick keeps true.
final class BadgeService {
    private(set) var badges: [String: String] = [:]
    private let queue = DispatchQueue(label: "com.marafa.macbar.badges", qos: .utility)
    private var timer: Timer?
    var onChange: (() -> Void)?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    private func poll() {
        queue.async { [weak self] in
            let result = Self.read()
            DispatchQueue.main.async {
                guard let self, result != self.badges else { return }
                self.badges = result
                self.onChange?()
            }
        }
    }

    /// Keyed by bundle identifier.
    private static func read() -> [String: String] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [:] }
        let root = AXUIElement.app(dock.processIdentifier)
        root.setTimeout(0.5)
        var result: [String: String] = [:]
        let lists: [AXUIElement] = root.attribute(kAXChildrenAttribute) ?? []
        for list in lists {
            let items: [AXUIElement] = list.attribute(kAXChildrenAttribute) ?? []
            for item in items {
                guard let label: String = item.attribute("AXStatusLabel"), !label.isEmpty,
                      let url: URL = item.attribute(kAXURLAttribute),
                      let id = Bundle(url: url)?.bundleIdentifier else { continue }
                result[id] = label
            }
        }
        return result
    }
}

/// Track position for Music, Spotify and VLC via AppleScript (needs Automation permission).
final class PlayerService {
    private(set) var progress: [String: Double] = [:]
    private(set) var artworkColor: RGBA?
    private let queue = AppleScriptRunner.queue
    private var timer: Timer?
    private var lastTrackKey = ""
    var wantsArtwork = false
    var enabled = true
    var onChange: (() -> Void)?

    private static let players: [(id: String, script: String)] = [
        ("com.apple.Music", """
            tell application id "com.apple.Music"
                if player state is stopped then return {-1, 0}
                return {player position, duration of current track}
            end tell
            """),
        ("com.spotify.client", """
            tell application id "com.spotify.client"
                if player state is stopped then return {-1, 0}
                return {player position, (duration of current track) / 1000}
            end tell
            """),
        ("org.videolan.vlc", """
            tell application id "org.videolan.vlc"
                if not playing then return {-1, 0}
                return {current time, duration of current item}
            end tell
            """),
    ]

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let active = Self.players.filter { running.contains($0.id) }
        guard enabled || wantsArtwork, !active.isEmpty || !progress.isEmpty else { return }
        let wantsArtwork = self.wantsArtwork
        queue.async { [weak self] in
            guard let self else { return }
            var result: [String: Double] = [:]
            if self.enabled {
                for player in active {
                    guard let desc = Self.run(player.script), desc.numberOfItems == 2,
                          let pos = desc.atIndex(1)?.doubleValue, let dur = desc.atIndex(2)?.doubleValue,
                          pos >= 0, dur > 0 else { continue }
                    result[player.id] = pos / dur
                }
            }
            var color = self.artworkColor
            if wantsArtwork, running.contains("com.apple.Music") { color = self.musicArtworkColor() ?? color }
            DispatchQueue.main.async {
                guard result != self.progress || color != self.artworkColor else { return }
                self.progress = result
                self.artworkColor = color
                self.onChange?()
            }
        }
    }

    private func musicArtworkColor() -> RGBA? {
        let key = Self.run("""
            tell application id "com.apple.Music" to return (name of current track) & "|" & (album of current track)
            """)?.stringValue ?? ""
        guard !key.isEmpty else { return nil }
        if key == lastTrackKey { return artworkColor }
        lastTrackKey = key
        guard let data = Self.run("""
            tell application id "com.apple.Music" to return raw data of artwork 1 of current track
            """)?.data, let image = NSImage(data: data) else { return nil }
        return Self.dominantColor(of: image)
    }

    static func dominantColor(of image: NSImage) -> RGBA? {
        let side = 48
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: side * 4, bitsPerPixel: 32) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.bitmapData else { return nil }
        let pixels = Array(UnsafeBufferPointer(start: data, count: side * side * 4))
        return Palettes.dominantColor(rgba: pixels, width: side, height: side)
    }

    private static func run(_ source: String) -> NSAppleEventDescriptor? { AppleScriptRunner.runOnQueue(source) }
}

/// CPU and memory per app, sampled while the activity modifier is held.
final class ActivityService {
    private(set) var samples: [pid_t: ActivitySample]?
    private var lastCPU: [pid_t: (time: UInt64, at: UInt64)] = [:]
    private var modifierTimer: Timer?
    private var sampleTimer: Timer?
    private var timebase = mach_timebase_info_data_t()
    var modifier: ActivityModifier = .rightControl
    var pids: () -> [pid_t] = { [] }
    var onChange: (() -> Void)?

    init() { mach_timebase_info(&timebase) }

    func start() {
        modifierTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.checkModifier() }
    }

    private func isHeld() -> Bool {
        let raw = CGEventSource.flagsState(.combinedSessionState).rawValue
        let flags = CGEventFlags(rawValue: raw)
        // Device-dependent bits (NX_DEVICE*KEYMASK) tell left from right.
        switch modifier {
        case .disabled: return false
        case .rightControl: return raw & 0x2000 != 0
        case .leftControl: return raw & 0x0001 != 0
        case .control: return flags.contains(.maskControl)
        case .rightOption: return raw & 0x0040 != 0
        case .option: return flags.contains(.maskAlternate)
        case .rightCommand: return raw & 0x0010 != 0
        case .command: return flags.contains(.maskCommand)
        case .function: return flags.contains(.maskSecondaryFn)
        }
    }

    private func checkModifier() {
        let held = isHeld()
        if held && sampleTimer == nil {
            sample()
            sampleTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.sample() }
        } else if !held && sampleTimer != nil {
            sampleTimer?.invalidate()
            sampleTimer = nil
            lastCPU.removeAll()
            samples = nil
            onChange?()
        }
    }

    private func sample() {
        let now = mach_absolute_time()
        var result: [pid_t: ActivitySample] = [:]
        for pid in pids() {
            var info = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) == 0
                }
            }
            guard ok else { continue }
            let cpuTime = info.ri_user_time + info.ri_system_time
            var percent = 0.0
            if let last = lastCPU[pid], now > last.at {
                let elapsed = Double(now - last.at) * Double(timebase.numer) / Double(timebase.denom)
                let used = Double(cpuTime &- last.time) * Double(timebase.numer) / Double(timebase.denom)
                percent = max(0, used / elapsed * 100)
            }
            lastCPU[pid] = (cpuTime, now)
            result[pid] = ActivitySample(cpu: percent, memory: Int64(info.ri_phys_footprint))
        }
        samples = result
        onChange?()
    }
}

final class TrashService {
    private(set) var count: Int?
    private(set) var isFull = false
    private var timer: Timer?
    var onChange: (() -> Void)?
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    /// Set once the user opens the Trash menu, so Finder's Automation prompt is never unprompted.
    var finderFallbackEnabled = false
    private var lastFinderQuery = Date.distantPast

    func poll() {
        if let items = try? FileManager.default.contentsOfDirectory(atPath: Self.url.path) {
            update(items.filter { !$0.hasPrefix(".") }.count)
            return
        }
        // Without Full Disk Access, ask Finder instead (Automation), at most once a minute.
        guard finderFallbackEnabled, Date().timeIntervalSince(lastFinderQuery) > 60 else { return }
        lastFinderQuery = Date()
        AppleScriptRunner.run("tell application \"Finder\" to return count of items of trash") { [weak self] result in
            self?.update(result.map { Int($0.int32Value) })
        }
    }

    func refreshFromFinder() {
        finderFallbackEnabled = true
        lastFinderQuery = .distantPast
        poll()
    }

    private func update(_ newCount: Int?) {
        let full = (newCount ?? 0) > 0
        guard newCount != count || full != isFull else { return }
        count = newCount
        isFull = full
        onChange?()
    }

    func open() { NSWorkspace.shared.open(Self.url) }

    func empty() {
        AppleScriptRunner.run("tell application \"Finder\" to empty trash") { [weak self] _ in
            self?.lastFinderQuery = .distantPast
            self?.poll()
        }
    }

    func moveToTrash(_ urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { _, _ in DispatchQueue.main.async { self.poll() } }
    }
}
