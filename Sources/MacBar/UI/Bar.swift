import AppKit
import MacBarCore

struct ActivitySample: Equatable { let cpu: Double; let memory: Int64 }

struct StatusSnapshot: Equatable {
    var hasBattery = false
    var batteryPercent = 0
    var charging = false
    var pluggedIn = false
    var muted = false
    var volume: Float = 0.5
    var trashCount: Int?
    var trashFull = false
    var deviceCount = 0
    var clockTime = ""
    var clockDate = ""
    var desktops: [Desktop] = []
    var currentDesktop: UInt64?
}

struct BarAppEntry: Equatable {
    let app: AppInfo
    let windows: [WindowInfo]
}

struct BarContent: Equatable {
    var entries: [BarAppEntry] = []
    var favorites: [String] = []
    var badges: [String: String] = [:]
    var flashing: Set<String> = []
    var progress: [String: Double] = [:]
    var activity: [pid_t: ActivitySample]?
    var status = StatusSnapshot()
}

protocol BarActionHandler: AnyObject {
    func bar(_ bar: BarController, tile: TileModel, button: PointerButton, event: NSEvent, view: NSView)
    func bar(_ bar: BarController, hoverTile tile: TileModel?, view: NSView?)
    func bar(_ bar: BarController, springLoad tile: TileModel)
    func bar(_ bar: BarController, dropFiles urls: [URL], onApp app: AppInfo) -> Bool
    func bar(_ bar: BarController, favoriteAt index: Int, button: PointerButton, event: NSEvent, view: NSView)
    func bar(_ bar: BarController, dropFiles urls: [URL], onFavoriteAt index: Int) -> Bool
    func bar(_ bar: BarController, addFavorites paths: [String], at index: Int)
    func bar(_ bar: BarController, moveFavorite from: Int, to: Int)
    func bar(_ bar: BarController, moveApp id: String, before: String?)
    func bar(_ bar: BarController, status kind: StatusKind, button: PointerButton, event: NSEvent, view: NSView)
    func bar(_ bar: BarController, hoverStatus kind: StatusKind, hovering: Bool, view: NSView)
    func bar(_ bar: BarController, dropFiles urls: [URL], onStatus kind: StatusKind) -> Bool
    func bar(_ bar: BarController, backgroundClick button: PointerButton, event: NSEvent)
    func bar(_ bar: BarController, setRows rows: Int)
    func bar(_ bar: BarController, setCustomSize value: Double)
    func barShouldStayRevealed(_ bar: BarController) -> Bool
}

final class BarPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 40),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        becomesKeyOnlyIfNeeded = true
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class BarController {
    let screen: NSScreen
    let isHome: Bool
    weak var handler: BarActionHandler?
    let panel = BarPanel()
    let view: BarView
    private(set) var settings = BarSettings()
    private(set) var content = BarContent()
    private(set) var tiles: [TileModel] = []
    private var lastRender: (BarContent, BarSettings, Palette, CGFloat, NSRect)?
    private(set) var targetFrame: NSRect = .zero
    private(set) var revealed = true
    private var autoHideTimer: Timer?
    private var hideDeadline: Date?
    private var isDraggingEdge = false
    private var metrics = TileMetrics.medium

    init(screen: NSScreen, isHome: Bool) {
        self.screen = screen
        self.isHome = isHome
        view = BarView(frame: panel.contentRect(forFrameRect: panel.frame))
        view.controller = self
        panel.contentView = view
    }

    func invalidate() { lastRender = nil }

    func tileView(id: String) -> NSView? { view.tileView(id: id) }

    func statusView(_ kind: StatusKind) -> NSView? { view.statusView(kind) }

    func close() {
        autoHideTimer?.invalidate()
        panel.orderOut(nil)
    }

    func render(_ content: BarContent, settings: BarSettings, palette: Palette, primaryWidth: CGFloat) {
        if let last = lastRender, last.0 == content, last.1 == settings, last.2 == palette, last.3 == primaryWidth,
           last.4 == screen.frame {
            return
        }
        lastRender = (content, settings, palette, primaryWidth, screen.frame)
        self.settings = settings
        self.content = content
        let vertical = settings.edge.isVertical
        let m = TileMetrics.forSize(settings.size, custom: settings.customSize, primaryScreenWidth: primaryWidth)
        metrics = m
        let rows = min(max(settings.rows, 1), 5)
        let line = m.lineThickness(showTitles: settings.showAppTitles, vertical: vertical)
        let pad = BarView.padding
        let thickness = CGFloat(rows) * line + pad * 2

        let statusKinds = BarController.statusKinds(settings: settings, status: content.status)
        let span = BarGeometry.span(screen: screen.frame, menuBarInset: screen.menuBarInset, edge: settings.edge,
                                    pinStart: settings.pinStart, pinEnd: settings.pinEnd, offsets: offsets(settings))
        let spanLength = span.max - span.min

        view.prepare(palette: palette, metrics: m, settings: settings, lineThickness: line, rows: rows,
                     content: content, statusKinds: statusKinds)
        let fixed = view.fixedLength()
        let available = max(spanLength - fixed - pad * 2, m.rowThickness)

        let preferred = m.preferredTileLength(showTitles: settings.showAppTitles, vertical: vertical)
        let minimum = m.minimumTileLength(showTitles: settings.showAppTitles, vertical: vertical)
        let capacity = Grouping.capacity(rows: rows, available: available, minimumTileLength: minimum)
        let candidates = content.entries.map { GroupCandidate(id: $0.app.id, windowCount: $0.windows.count) }
        let grouped = Grouping.groupedIDs(candidates, mode: settings.grouping, capacity: capacity,
                                          forced: Set(settings.alwaysGroupApps))
        let tiles = BarController.tiles(content: content, grouped: grouped, settings: settings)
        self.tiles = tiles
        let tileLength = Grouping.tileLength(count: tiles.count, rows: rows, available: available,
                                             preferred: preferred, minimum: minimum)
        let perLine = Grouping.tilesPerLine(count: tiles.count, rows: rows)
        let contentLength = fixed + CGFloat(perLine) * tileLength + pad * 2

        let frame = BarGeometry.frame(screen: screen.frame, menuBarInset: screen.menuBarInset, edge: settings.edge,
                                      pinStart: settings.pinStart, pinEnd: settings.pinEnd, offsets: offsets(settings),
                                      contentLength: contentLength, thickness: thickness)
        let frameChanged = frame != targetFrame
        targetFrame = frame
        if revealed {
            if frameChanged {
                if panel.isVisible && !isDraggingEdge {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.12
                        panel.animator().setFrame(frame, display: true)
                    }
                } else {
                    panel.setFrame(frame, display: true)
                }
            }
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
        view.layoutContent(tiles: tiles, tileLength: tileLength, size: frame.size)
        panel.invalidateShadow()
        updateAutoHide()
    }

    private func offsets(_ s: BarSettings) -> EdgeOffsets {
        EdgeOffsets(top: CGFloat(s.pinTopOffset), right: CGFloat(s.pinRightOffset),
                    bottom: CGFloat(s.pinBottomOffset), left: CGFloat(s.pinLeftOffset))
    }

    static func statusKinds(settings: BarSettings, status: StatusSnapshot) -> [StatusKind] {
        var kinds: [StatusKind] = []
        if settings.showDesktops && !status.desktops.isEmpty { kinds.append(.desktops) }
        if settings.showDevices { kinds.append(.devices) }
        if settings.showBattery && status.hasBattery { kinds.append(.battery) }
        if settings.showSound { kinds.append(.sound) }
        if settings.showTrash { kinds.append(.trash) }
        if settings.showClock { kinds.append(.clock) }
        return kinds
    }

    static func tiles(content: BarContent, grouped: Set<String>, settings: BarSettings) -> [TileModel] {
        var result: [TileModel] = []
        for entry in content.entries {
            let app = entry.app
            let name = settings.renamedApps[app.bundleID].flatMap { $0.isEmpty ? nil : $0 } ?? app.name
            let badge = Formatting.badgeText(content.badges[app.id])
            let progress = settings.showAppPlayerProgress ? content.progress[app.id] : nil
            let activity = content.activity?[app.pid].map { "\(Formatting.cpu($0.cpu)) \(Formatting.memory($0.memory))" }
            let dev = settings.developerMode ? "PID \(app.pid)" : nil
            if grouped.contains(app.id) || entry.windows.isEmpty {
                result.append(TileModel(id: "app:\(app.id)", app: app, kind: entry.windows.isEmpty ? .app : .group,
                                        title: name, badge: badge, progress: progress, windowCount: entry.windows.count,
                                        isActive: app.isActive, isMinimized: false, activity: activity,
                                        developerText: dev, documentIcon: nil))
                continue
            }
            let single = entry.windows.count == 1
            for (i, w) in entry.windows.enumerated() {
                let title = single && !settings.singleWindowUsesTitle ? name : (w.title.isEmpty ? name : w.title)
                result.append(TileModel(id: "win:\(w.id)", app: app, kind: .window(w), title: title,
                                        badge: i == 0 ? badge : nil, progress: i == 0 ? progress : nil,
                                        windowCount: entry.windows.count, isActive: w.isFocused && app.isActive,
                                        isMinimized: w.isMinimized, activity: i == 0 ? activity : nil,
                                        developerText: settings.developerMode ? "PID \(app.pid)  WID \(w.id)" : nil,
                                        documentIcon: settings.useAppIconForWindows ? nil : w.documentURL))
            }
        }
        return result
    }

    // MARK: Edge dragging: plain drag resizes, Option-drag changes rows

    func beginRowDrag() { isDraggingEdge = true }

    func continueRowDrag() {
        let mouse = NSEvent.mouseLocation
        let f = targetFrame
        let thickness: CGFloat
        switch settings.edge {
        case .bottom: thickness = mouse.y - f.minY
        case .top: thickness = f.maxY - mouse.y
        case .left: thickness = mouse.x - f.minX
        case .right: thickness = f.maxX - mouse.x
        }
        if NSEvent.modifierFlags.contains(.option) {
            let rows = Grouping.rows(forDraggedThickness: thickness, lineThickness: view.lineThickness,
                                     padding: BarView.padding * 2)
            if rows != settings.rows { handler?.bar(self, setRows: rows) }
            return
        }
        // Vertical bars with titles are wider than one row's thickness; keep that ratio.
        let ratio = metrics.rowThickness > 0 ? view.lineThickness / metrics.rowThickness : 1
        let rowThickness = (thickness - BarView.padding * 2) / CGFloat(max(settings.rows, 1)) / max(ratio, 1)
        let value = TileMetrics.customValue(forRowThickness: rowThickness)
        let current = TileMetrics.customValue(forRowThickness: metrics.rowThickness)
        if settings.size != .custom || abs(value - current) >= 0.02 { handler?.bar(self, setCustomSize: value) }
    }

    func endRowDrag() { isDraggingEdge = false }

    // MARK: Auto-hide

    private func updateAutoHide() {
        if settings.autoHide {
            if autoHideTimer == nil {
                autoHideTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                    self?.pollAutoHide()
                }
            }
        } else {
            autoHideTimer?.invalidate()
            autoHideTimer = nil
            if !revealed { reveal() }
        }
    }

    private func pollAutoHide() {
        let mouse = NSEvent.mouseLocation
        if revealed {
            let inside = targetFrame.insetBy(dx: -6, dy: -6).contains(mouse)
            if inside || handler?.barShouldStayRevealed(self) == true {
                hideDeadline = nil
            } else if let deadline = hideDeadline {
                if Date() >= deadline { conceal() }
            } else {
                hideDeadline = Date().addingTimeInterval(settings.autoHideDelay)
            }
        } else if isAtRevealEdge(mouse) {
            reveal()
        }
    }

    private func isAtRevealEdge(_ p: NSPoint) -> Bool {
        let s = screen.frame
        let f = targetFrame
        switch settings.edge {
        case .bottom: return p.y <= s.minY + 2 && p.x >= f.minX && p.x <= f.maxX
        case .top: return p.y >= s.maxY - screen.menuBarInset - 2 && p.y <= s.maxY - screen.menuBarInset + 1
            && p.x >= f.minX && p.x <= f.maxX
        case .left: return p.x <= s.minX + 2 && p.y >= f.minY && p.y <= f.maxY
        case .right: return p.x >= s.maxX - 2 && p.y >= f.minY && p.y <= f.maxY
        }
    }

    private var concealedFrame: NSRect {
        let f = targetFrame
        switch settings.edge {
        case .bottom: return f.offsetBy(dx: 0, dy: -f.height)
        case .top: return f.offsetBy(dx: 0, dy: f.height)
        case .left: return f.offsetBy(dx: -f.width, dy: 0)
        case .right: return f.offsetBy(dx: f.width, dy: 0)
        }
    }

    func toggleConcealed() {
        if revealed { conceal() } else { reveal() }
    }

    func conceal() {
        guard revealed else { return }
        revealed = false
        hideDeadline = nil
        handler?.bar(self, hoverTile: nil, view: nil)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            panel.animator().setFrame(concealedFrame, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, !self.revealed else { return }
            self.panel.orderOut(nil)
        })
    }

    func reveal() {
        guard !revealed else { return }
        revealed = true
        hideDeadline = nil
        panel.setFrame(concealedFrame, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            panel.animator().setFrame(targetFrame, display: true)
            panel.animator().alphaValue = 1
        }
    }
}

final class BarView: NSView {
    static let padding: CGFloat = 4
    static let separatorLength: CGFloat = 9

    weak var controller: BarController?
    private let material = NSVisualEffectView()
    private let overlay = OverlayView()
    private var palette = defaultPalette
    private var metrics = TileMetrics.medium
    private var settings = BarSettings()
    private(set) var lineThickness: CGFloat = 38
    private var rows = 1
    private var content = BarContent()
    private var statusKinds: [StatusKind] = []

    private var tileViews: [String: TileView] = [:]
    private var orderedTiles: [TileView] = []
    private var favoriteViews: [FavoriteView] = []
    private var statusViews: [StatusKind: StatusItemView] = [:]
    private var separators: [CGFloat] = []
    private var favoritesRegion: NSRect = .zero
    private var resizing = false
    private var layoutSize: NSSize = .zero

    private var vertical: Bool { settings.edge.isVertical }

    func tileView(id: String) -> TileView? { tileViews[id] }

    func statusView(_ kind: StatusKind) -> StatusItemView? { statusViews[kind] }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        material.blendingMode = .behindWindow
        material.state = .active
        material.material = .menu
        material.autoresizingMask = [.width, .height]
        material.frame = bounds
        addSubview(material)
        overlay.frame = bounds
        overlay.autoresizingMask = [.width, .height]
        overlay.drawer = { [weak self] in self?.drawOverlay() }
        addSubview(overlay)
        registerForDraggedTypes([internalDragType, .fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Content

    func prepare(palette: Palette, metrics: TileMetrics, settings: BarSettings, lineThickness: CGFloat, rows: Int,
                 content: BarContent, statusKinds: [StatusKind]) {
        self.palette = palette
        self.metrics = metrics
        self.settings = settings
        self.lineThickness = lineThickness
        self.rows = rows
        self.content = content
        self.statusKinds = statusKinds
        updateBackdrop()
        syncFavorites()
        syncStatus()
    }

    private var crossSize: CGFloat { CGFloat(rows) * lineThickness }

    private func statusLength(_ v: StatusItemView) -> CGFloat {
        v.preferredLength(rowThickness: metrics.rowThickness, crossSize: crossSize)
    }

    private var menuLength: CGFloat { settings.menuAbout ? metrics.rowThickness : 0 }

    private var favoritesLength: CGFloat {
        CGFloat(Grouping.tilesPerLine(count: favoriteViews.count, rows: rows)) * metrics.rowThickness
    }

    private var leadingLength: CGFloat {
        var len = menuLength + favoritesLength
        if menuLength > 0 || !favoriteViews.isEmpty { len += Self.separatorLength }
        return len
    }

    private var trailingLength: CGFloat {
        let views = statusKinds.compactMap { statusViews[$0] }
        guard !views.isEmpty else { return 0 }
        return views.reduce(Self.separatorLength) { $0 + statusLength($1) }
    }

    func fixedLength() -> CGFloat { leadingLength + trailingLength }

    private func syncFavorites() {
        while favoriteViews.count > content.favorites.count { favoriteViews.removeLast().removeFromSuperview() }
        while favoriteViews.count < content.favorites.count {
            let v = FavoriteView(frame: .zero)
            addSubview(v)
            favoriteViews.append(v)
        }
        for (i, v) in favoriteViews.enumerated() {
            v.path = content.favorites[i]
            v.palette = palette
            v.metrics = metrics
            v.dragPayload = "fav:\(i)"
            v.onClick = { [weak self, weak v] button, event in
                guard let self, let v, let c = self.controller else { return }
                c.handler?.bar(c, favoriteAt: i, button: button, event: event, view: v)
            }
            let path = v.path
            v.onDropFiles = path.hasSuffix(".app") ? { [weak self] urls in
                guard let self, let c = self.controller else { return false }
                return c.handler?.bar(c, dropFiles: urls, onFavoriteAt: i) ?? false
            } : nil
        }
    }

    private func syncStatus() {
        let wanted = Set(statusKinds + (settings.menuAbout ? [.menu] : []))
        for (kind, v) in statusViews where !wanted.contains(kind) {
            v.removeFromSuperview()
            statusViews[kind] = nil
        }
        for kind in wanted where statusViews[kind] == nil {
            let v = StatusItemView(kind: kind)
            v.onClick = { [weak self, weak v] button, event in
                guard let self, let v, let c = self.controller else { return }
                c.handler?.bar(c, status: kind, button: button, event: event, view: v)
            }
            v.onHover = { [weak self, weak v] hovering in
                guard let self, let v, let c = self.controller else { return }
                c.handler?.bar(c, hoverStatus: kind, hovering: hovering, view: v)
            }
            if kind == .trash {
                v.onDropFiles = { [weak self] urls in
                    guard let self, let c = self.controller else { return false }
                    return c.handler?.bar(c, dropFiles: urls, onStatus: .trash) ?? false
                }
            }
            addSubview(v)
            statusViews[kind] = v
        }
        let s = content.status
        for (kind, v) in statusViews {
            v.palette = palette
            v.metrics = metrics
            v.vertical = vertical
            switch kind {
            case .menu:
                let icon = settings.menuIcon
                if icon.hasPrefix("/") {
                    v.image = MenuIconCache.image(at: icon)
                    v.symbolName = BarSettings.defaultMenuIcon
                } else {
                    v.image = nil
                    v.symbolName = NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil
                        ? icon : BarSettings.defaultMenuIcon
                }
                v.toolTip = "MacBar"
            case .desktops:
                v.desktops = s.desktops.map { ($0.number, $0.id == s.currentDesktop) }
                v.toolTip = "Desktops: click to switch, right-click for Mission Control"
            case .devices:
                v.symbolName = "externaldrive.connected.to.line.below"
                v.badge = nil
                v.toolTip = "Devices"
            case .battery:
                let level = s.batteryPercent >= 88 ? 100 : s.batteryPercent >= 63 ? 75 : s.batteryPercent >= 38 ? 50
                    : s.batteryPercent >= 13 ? 25 : 0
                v.symbolName = s.charging ? "battery.100percent.bolt" : "battery.\(level)percent"
                v.toolTip = "Battery \(s.batteryPercent)%" + (s.charging ? ", charging" : "")
            case .sound:
                v.symbolName = s.muted ? "speaker.slash.fill"
                    : s.volume < 0.01 ? "speaker.fill" : s.volume < 0.34 ? "speaker.wave.1.fill"
                    : s.volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
                v.toolTip = s.muted ? "Sound (muted)" : "Sound \(Int((s.volume * 100).rounded()))%"
            case .trash:
                v.image = IconProvider.trash(full: s.trashFull).copy() as? NSImage
                v.badge = (s.trashCount ?? 0) > 0 ? "\(s.trashCount!)" : nil
                v.toolTip = "Trash"
            case .clock:
                v.text = s.clockTime
                v.secondaryText = s.clockDate
                v.toolTip = nil
            }
        }
    }

    private func updateBackdrop() {
        let floating = !(settings.pinStart && settings.pinEnd)
            || [settings.pinTopOffset, settings.pinRightOffset, settings.pinBottomOffset, settings.pinLeftOffset]
                .contains { $0 > 0 }
        let radius: CGFloat = floating ? 12 : 0
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        material.isHidden = !palette.usesMaterial
        layer?.backgroundColor = palette.usesMaterial
            ? palette.background.nsColor.withAlphaComponent(palette.background.a * 0.35).cgColor
            : palette.background.nsColor.cgColor
        layer?.borderWidth = palette.bevel ? 0 : 0.5
        layer?.borderColor = palette.foreground.nsColor.withAlphaComponent(0.12).cgColor
        overlay.needsDisplay = true
    }

    // MARK: Layout

    /// Lays out against the target size: the panel may still be animating from its old frame.
    func layoutContent(tiles: [TileModel], tileLength: CGFloat, size: NSSize) {
        layoutSize = size
        let mainLength = vertical ? size.height : size.width
        let pad = Self.padding
        separators.removeAll()

        // Tiles: reuse views by identity so hover/flash state survives refreshes.
        var next: [String: TileView] = [:]
        orderedTiles = tiles.map { model in
            let v = tileViews[model.id] ?? makeTileView()
            v.model = model
            v.palette = palette
            v.metrics = metrics
            v.showTitle = settings.showAppTitles
            v.flashing = content.flashing.contains(model.app.id)
            v.dragPayload = "tile:\(model.app.id)"
            next[model.id] = v
            return v
        }
        for (id, v) in tileViews where next[id] == nil { v.removeFromSuperview() }
        tileViews = next

        var cursor = pad
        if settings.menuAbout, let menu = statusViews[.menu] {
            place(menu, main: cursor, length: metrics.rowThickness, line: nil)
            cursor += metrics.rowThickness
        }
        let favStart = cursor
        for (i, v) in favoriteViews.enumerated() {
            let pos = Grouping.gridPosition(index: i, count: favoriteViews.count, rows: rows)
            place(v, main: favStart + CGFloat(pos.slot) * metrics.rowThickness, length: metrics.rowThickness, line: pos.line)
        }
        cursor += favoritesLength
        favoritesRegion = regionRect(main: favStart, length: max(favoritesLength, metrics.rowThickness))
        if leadingLength > 0 {
            if settings.menuAbout && !favoriteViews.isEmpty { separators.append(favStart) }
            separators.append(cursor + Self.separatorLength / 2)
            cursor += Self.separatorLength
        }

        let trailingStart = mainLength - pad - trailingLength
        let perLine = Grouping.tilesPerLine(count: orderedTiles.count, rows: rows)
        let tilesLength = CGFloat(perLine) * tileLength
        var tilesStart = cursor
        if settings.centerAlignment { tilesStart = max(cursor, ((mainLength - tilesLength) / 2).rounded()) }
        if tilesStart + tilesLength > trailingStart { tilesStart = cursor }
        for (i, v) in orderedTiles.enumerated() {
            let pos = Grouping.gridPosition(index: i, count: orderedTiles.count, rows: rows)
            place(v, main: tilesStart + CGFloat(pos.slot) * tileLength, length: tileLength, line: pos.line)
        }

        var tcursor = trailingStart
        if trailingLength > 0 {
            separators.append(tcursor + Self.separatorLength / 2)
            tcursor += Self.separatorLength
        }
        for kind in statusKinds {
            guard let v = statusViews[kind] else { continue }
            let len = statusLength(v)
            place(v, main: tcursor, length: len, line: nil)
            tcursor += len
        }
        overlay.needsDisplay = true
    }

    private func makeTileView() -> TileView {
        let v = TileView(frame: .zero)
        v.onClick = { [weak self, weak v] button, event in
            guard let self, let v, let model = v.model, let c = self.controller else { return }
            c.handler?.bar(c, tile: model, button: button, event: event, view: v)
        }
        v.onHover = { [weak self, weak v] hovering in
            guard let self, let v, let c = self.controller else { return }
            c.handler?.bar(c, hoverTile: hovering ? v.model : nil, view: hovering ? v : nil)
        }
        v.onDropFiles = { [weak self, weak v] urls in
            guard let self, let v, let model = v.model, let c = self.controller else { return false }
            return c.handler?.bar(c, dropFiles: urls, onApp: model.app) ?? false
        }
        v.onSpringLoad = { [weak self, weak v] in
            guard let self, let v, let model = v.model, let c = self.controller else { return }
            c.handler?.bar(c, springLoad: model)
        }
        addSubview(v)
        return v
    }

    private func regionRect(main: CGFloat, length: CGFloat) -> NSRect {
        vertical
            ? NSRect(x: 0, y: layoutSize.height - main - length, width: layoutSize.width, height: length)
            : NSRect(x: main, y: 0, width: length, height: layoutSize.height)
    }

    /// `line == nil` spans every row.
    private func place(_ v: NSView, main: CGFloat, length: CGFloat, line: Int?) {
        let pad = Self.padding
        let lines = CGFloat(rows)
        let frame: NSRect
        if vertical {
            let y = layoutSize.height - main - length
            if let line {
                frame = NSRect(x: pad + CGFloat(line) * lineThickness, y: y, width: lineThickness, height: length)
            } else {
                frame = NSRect(x: pad, y: y, width: lines * lineThickness, height: length)
            }
        } else if let line {
            frame = NSRect(x: main, y: layoutSize.height - pad - CGFloat(line + 1) * lineThickness,
                           width: length, height: lineThickness)
        } else {
            frame = NSRect(x: main, y: pad, width: length, height: lines * lineThickness)
        }
        if v.frame != frame { v.frame = frame }
    }

    private func drawOverlay() {
        if palette.bevel {
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(rect: vertical ? NSRect(x: 0, y: 0, width: 1, height: bounds.height)
                                        : NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)).fill()
            NSColor.black.withAlphaComponent(0.35).setFill()
            NSBezierPath(rect: vertical ? NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height)
                                        : NSRect(x: 0, y: 0, width: bounds.width, height: 1)).fill()
        }
        guard settings.showFavoriteSeparators || palette.bevel else { return }
        palette.foreground.nsColor.withAlphaComponent(0.22).setFill()
        let inset = Self.padding + 4
        for pos in separators {
            let r = vertical
                ? NSRect(x: inset, y: bounds.height - pos, width: bounds.width - inset * 2, height: 1)
                : NSRect(x: pos, y: inset, width: 1, height: bounds.height - inset * 2)
            NSBezierPath(rect: r).fill()
        }
    }

    // MARK: Background mouse handling (rows resize strip, clicks)

    private func inResizeStrip(_ p: NSPoint) -> Bool {
        let strip = Self.padding + 1
        switch settings.edge {
        case .bottom: return p.y >= bounds.height - strip
        case .top: return p.y <= strip
        case .left: return p.x >= bounds.width - strip
        case .right: return p.x <= strip
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways,
                                                              .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if inResizeStrip(p) {
            (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
        } else if !resizing {
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        if !resizing { NSCursor.arrow.set() }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        resizing = inResizeStrip(p)
        if resizing { controller?.beginRowDrag() }
    }

    override func mouseDragged(with event: NSEvent) {
        if resizing { controller?.continueRowDrag() }
    }

    override func mouseUp(with event: NSEvent) {
        if resizing {
            resizing = false
            controller?.endRowDrag()
            return
        }
        guard let c = controller else { return }
        c.handler?.bar(c, backgroundClick: .left, event: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let c = controller else { return }
        c.handler?.bar(c, backgroundClick: .right, event: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2, let c = controller else { return }
        c.handler?.bar(c, backgroundClick: .middle, event: event)
    }

    // MARK: Drops on the bar itself (reordering, adding favorites)

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { dragOperation(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { dragOperation(sender) }

    private func dragOperation(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.string(forType: internalDragType) != nil { return .move }
        let p = convert(sender.draggingLocation, from: nil)
        return favoritesRegion.insetBy(dx: -8, dy: -8).contains(p) && !BarItemView.fileURLs(sender).isEmpty ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let c = controller, let handler = c.handler else { return false }
        let p = convert(sender.draggingLocation, from: nil)
        let inFavorites = favoritesRegion.insetBy(dx: -8, dy: -8).contains(p)
        if let payload = sender.draggingPasteboard.string(forType: internalDragType) {
            if payload.hasPrefix("fav:"), let from = Int(payload.dropFirst(4)) {
                handler.bar(c, moveFavorite: from, to: favoriteInsertionIndex(p))
                return true
            }
            if payload.hasPrefix("tile:") {
                let id = String(payload.dropFirst(5))
                if inFavorites {
                    if let path = content.entries.first(where: { $0.app.id == id })?.app.bundleURL?.path {
                        handler.bar(c, addFavorites: [path], at: favoriteInsertionIndex(p))
                    }
                } else {
                    handler.bar(c, moveApp: id, before: appInsertionID(p, excluding: id))
                }
                return true
            }
            return false
        }
        let urls = BarItemView.fileURLs(sender)
        guard inFavorites, !urls.isEmpty else { return false }
        handler.bar(c, addFavorites: urls.map(\.path), at: favoriteInsertionIndex(p))
        return true
    }

    private func mainPosition(_ p: NSPoint) -> CGFloat { vertical ? bounds.height - p.y : p.x }

    private func mainCenter(_ v: NSView) -> CGFloat { vertical ? bounds.height - v.frame.midY : v.frame.midX }

    private func favoriteInsertionIndex(_ p: NSPoint) -> Int {
        let pos = mainPosition(p)
        return favoriteViews.firstIndex { mainCenter($0) > pos } ?? favoriteViews.count
    }

    private func appInsertionID(_ p: NSPoint, excluding id: String) -> String? {
        let pos = mainPosition(p)
        var seen = Set<String>()
        for v in orderedTiles {
            guard let model = v.model, model.app.id != id, seen.insert(model.app.id).inserted else { continue }
            if mainCenter(v) > pos { return model.app.id }
        }
        return nil
    }
}

/// Draws separators and bevels above the backdrop without taking mouse events.
final class OverlayView: NSView {
    var drawer: (() -> Void)?
    override func draw(_ dirtyRect: NSRect) { drawer?() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

enum MenuIconCache {
    private static var cache: [String: NSImage] = [:]

    static func image(at path: String) -> NSImage? {
        if let hit = cache[path] { return hit }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        cache[path] = image
        return image
    }
}
