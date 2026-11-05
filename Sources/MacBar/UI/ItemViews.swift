import AppKit
import MacBarCore

let internalDragType = NSPasteboard.PasteboardType("com.marafa.macbar.item")

let defaultPalette = Palette(background: RGBA(0.12, 0.12, 0.14, 0.85), foreground: RGBA(0.95, 0.95, 0.96),
                             secondary: RGBA(0.62, 0.62, 0.66), highlight: RGBA(0.3, 0.5, 1, 0.4))

/// Shared mouse, hover and drag-and-drop handling for everything that sits in the bar.
class BarItemView: NSView, NSDraggingSource {
    var palette = defaultPalette { didSet { needsDisplay = true } }
    var metrics = TileMetrics.medium { didSet { needsDisplay = true } }
    var onClick: ((PointerButton, NSEvent) -> Void)?
    var onHover: ((Bool) -> Void)?
    var onDropFiles: (([URL]) -> Bool)?
    var onSpringLoad: (() -> Void)?
    /// Internal drag payload, e.g. "tile:<appID>" or "fav:<index>".
    var dragPayload: String?

    private(set) var isHovered = false
    var isDropTarget = false { didSet { needsDisplay = true } }
    private var mouseDownEvent: NSEvent?
    private var dragging = false
    private var springTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }

    private func setHovered(_ value: Bool) {
        guard value != isHovered else { return }
        isHovered = value
        needsDisplay = true
        onHover?(value)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent, !dragging, let payload = dragPayload else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard hypot(dx, dy) > 5 else { return }
        dragging = true
        let item = NSPasteboardItem()
        item.setString(payload, forType: internalDragType)
        let dragItem = NSDraggingItem(pasteboardWriter: item)
        dragItem.setDraggingFrame(bounds, contents: snapshot())
        beginDraggingSession(with: [dragItem], event: down, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownEvent = nil }
        guard !dragging, mouseDownEvent != nil else { return }
        onClick?(.left, event)
    }

    override func rightMouseDown(with event: NSEvent) { onClick?(.right, event) }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { onClick?(.middle, event) }
    }

    func snapshot() -> NSImage {
        let image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: rep)
            image.addRepresentation(rep)
        }
        return image
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    // MARK: File drops

    static func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard onDropFiles != nil, !Self.fileURLs(sender).isEmpty else { return [] }
        isDropTarget = true
        springTimer?.invalidate()
        springTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { [weak self] _ in
            self?.onSpringLoad?()
        }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTarget = false
        springTimer?.invalidate()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTarget = false
        springTimer?.invalidate()
        return onDropFiles?(Self.fileURLs(sender)) ?? false
    }

    // MARK: Drawing helpers

    func drawHighlight(_ rect: NSRect, color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
    }

    func drawText(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        para.alignment = alignment
        let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: para])
        let h = ceil(str.size().height)
        str.draw(in: NSRect(x: rect.minX, y: (rect.midY - h / 2).rounded(), width: rect.width, height: h))
    }

    func drawCapsule(_ text: String, at point: NSPoint, fontSize: CGFloat, fill: NSColor, textColor: NSColor,
                     anchorRight: Bool = true) {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: textColor])
        let size = str.size()
        let h = ceil(size.height) + 1
        let w = max(h, ceil(size.width) + 8)
        let rect = NSRect(x: anchorRight ? point.x - w : point.x, y: point.y - h, width: w, height: h)
        fill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: h / 2, yRadius: h / 2).fill()
        str.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }

    func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: color))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
}

// MARK: - App and window tiles

struct TileModel: Equatable {
    enum Kind: Equatable { case app, group, window(WindowInfo) }

    let id: String
    let app: AppInfo
    let kind: Kind
    var title: String
    var badge: String?
    var progress: Double?
    var windowCount: Int
    var isActive: Bool
    var isMinimized: Bool
    var activity: String?
    var developerText: String?
    var documentIcon: URL?

    var window: WindowInfo? { if case let .window(w) = kind { return w } else { return nil } }

    static func == (a: TileModel, b: TileModel) -> Bool {
        a.id == b.id && a.app == b.app && a.kind == b.kind && a.title == b.title && a.badge == b.badge
            && a.progress == b.progress && a.windowCount == b.windowCount && a.isActive == b.isActive
            && a.isMinimized == b.isMinimized && a.activity == b.activity && a.developerText == b.developerText
    }
}

final class TileView: BarItemView {
    var model: TileModel? {
        didSet {
            guard model != oldValue else { return }
            needsDisplay = true
            toolTip = model.map { [$0.title, $0.developerText].compactMap { $0 }.joined(separator: "\n") }
        }
    }
    var showTitle = true { didSet { needsDisplay = true } }
    var flashing = false { didSet { if flashing != oldValue { updateFlash() } } }
    private var flashPhase = false
    private var flashTimer: Timer?

    private func updateFlash() {
        flashTimer?.invalidate()
        flashPhase = false
        if flashing {
            flashTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
                self?.flashPhase.toggle()
                self?.needsDisplay = true
            }
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let model else { return }
        let rect = bounds.insetBy(dx: 2, dy: 2)
        if flashPhase {
            drawHighlight(rect, color: NSColor.systemOrange.withAlphaComponent(0.75))
        } else if model.isActive || isDropTarget {
            drawHighlight(rect, color: palette.highlight.nsColor)
        } else if isHovered {
            drawHighlight(rect, color: palette.highlight.nsColor.withAlphaComponent(palette.highlight.a * 0.5))
        }

        if model.app.isLaunching { drawStripes(in: rect) }
        if model.app.isUnresponsive {
            drawHighlight(rect, color: NSColor.systemRed.withAlphaComponent(0.35))
        }

        let iconSize = min(metrics.iconSize, rect.height - 4, rect.width - 4)
        let titled = showTitle && !model.title.isEmpty && rect.width >= iconSize * 2.2
        let iconRect = titled
            ? NSRect(x: rect.minX + 6, y: (rect.midY - iconSize / 2).rounded(), width: iconSize, height: iconSize)
            : NSRect(x: (rect.midX - iconSize / 2).rounded(), y: (rect.midY - iconSize / 2).rounded(),
                     width: iconSize, height: iconSize)
        let icon = model.documentIcon.map { IconProvider.icon(forPath: $0.path) } ?? IconProvider.icon(for: model.app)
        let alpha: CGFloat = model.app.isHidden || model.isMinimized ? 0.45 : 1
        icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: alpha)

        if titled {
            let textRect = NSRect(x: iconRect.maxX + 6, y: rect.minY, width: rect.maxX - iconRect.maxX - 12, height: rect.height)
            let color = (model.isMinimized || model.app.isHidden ? palette.secondary : palette.foreground).nsColor
            drawText(model.title, in: textRect, font: .systemFont(ofSize: metrics.fontSize), color: color)
        }

        let badgeFont = max(9, metrics.fontSize - 2)
        if let badge = model.badge {
            drawCapsule(badge, at: NSPoint(x: iconRect.maxX + 5, y: iconRect.maxY + 3), fontSize: badgeFont,
                        fill: Theme.badgeColor, textColor: .white)
        }
        if model.windowCount > 1, case .group = model.kind, SettingsStore.shared.settings.showWindowCount {
            drawCapsule("\(model.windowCount)", at: NSPoint(x: iconRect.maxX + 5, y: iconRect.minY + badgeFont + 2),
                        fontSize: badgeFont - 1, fill: palette.foreground.nsColor.withAlphaComponent(0.85),
                        textColor: palette.background.nsColor.withAlphaComponent(1))
        }
        if let progress = model.progress {
            let track = NSRect(x: rect.minX + 4, y: rect.minY + 1, width: rect.width - 8, height: 2)
            palette.secondary.nsColor.withAlphaComponent(0.35).setFill()
            NSBezierPath(rect: track).fill()
            NSColor.controlAccentColor.setFill()
            NSBezierPath(rect: NSRect(x: track.minX, y: track.minY, width: track.width * min(max(progress, 0), 1),
                                      height: track.height)).fill()
        }
        if let activity = model.activity {
            let font = NSFont.monospacedDigitSystemFont(ofSize: max(8, metrics.fontSize - 3), weight: .semibold)
            let str = NSAttributedString(string: activity, attributes: [.font: font, .foregroundColor: NSColor.white])
            let size = str.size()
            let box = NSRect(x: rect.midX - size.width / 2 - 3, y: rect.minY + 1, width: size.width + 6, height: size.height)
            NSColor.black.withAlphaComponent(0.7).setFill()
            NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3).fill()
            str.draw(at: NSPoint(x: box.minX + 3, y: box.minY))
        }
    }

    private func drawStripes(in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).addClip()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 3
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: NSPoint(x: x, y: rect.minY))
            path.line(to: NSPoint(x: x + rect.height, y: rect.maxY))
            x += 9
        }
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - Favorites

final class FavoriteView: BarItemView {
    var path = "" { didSet { needsDisplay = true; toolTip = FileManager.default.displayName(atPath: path) } }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 2, dy: 2)
        if isHovered || isDropTarget {
            drawHighlight(rect, color: palette.highlight.nsColor.withAlphaComponent(palette.highlight.a * 0.6))
        }
        let s = min(metrics.iconSize, rect.height - 4, rect.width - 4)
        let iconRect = NSRect(x: (rect.midX - s / 2).rounded(), y: (rect.midY - s / 2).rounded(), width: s, height: s)
        let exists = FileManager.default.fileExists(atPath: path)
        IconProvider.icon(forPath: path).draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: exists ? 1 : 0.35)
    }
}

// MARK: - Status items (menu button, devices, battery, sound, trash, clock)

enum StatusKind: String, CaseIterable {
    case menu, desktops, devices, battery, sound, trash, clock
}

final class StatusItemView: BarItemView {
    let kind: StatusKind
    var symbolName = "circle" { didSet { needsDisplay = true } }
    var image: NSImage? { didSet { needsDisplay = true } }
    var text: String? { didSet { if text != oldValue { needsDisplay = true } } }
    var secondaryText: String? { didSet { if secondaryText != oldValue { needsDisplay = true } } }
    var badge: String? { didSet { needsDisplay = true } }
    var vertical = false
    /// Desktop numbers and whether each is current, for `.desktops`.
    var desktops: [(number: Int, current: Bool)] = [] {
        didSet { if !desktops.elementsEqual(oldValue, by: ==) { needsDisplay = true } }
    }

    init(kind: StatusKind) {
        self.kind = kind
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Main-axis length the item wants.
    func preferredLength(rowThickness: CGFloat, crossSize: CGFloat) -> CGFloat {
        if kind == .desktops { return CGFloat(max(desktops.count, 1)) * desktopCell(rowThickness) + 4 }
        guard kind == .clock, let text else { return rowThickness }
        let font = NSFont.monospacedDigitSystemFont(ofSize: metrics.fontSize, weight: .medium)
        if vertical {
            return secondaryText == nil ? rowThickness : (rowThickness * 1.3).rounded()
        }
        let twoLines = crossSize >= metrics.fontSize * 2.6
        let primary = (text as NSString).size(withAttributes: [.font: font]).width
        let secondary = secondaryText.map {
            ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: metrics.fontSize - 1)]).width
        } ?? 0
        let width = twoLines ? max(primary, secondary) : primary + (secondary > 0 ? secondary + 8 : 0)
        return ceil(width) + 20
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 2, dy: 2)
        if isHovered || isDropTarget {
            drawHighlight(rect, color: palette.highlight.nsColor.withAlphaComponent(palette.highlight.a * 0.6))
        }
        let fg = palette.foreground.nsColor

        if kind == .clock {
            drawClock(rect, color: fg)
            return
        }
        if kind == .desktops {
            drawDesktops(color: fg)
            return
        }
        let size = max(12, metrics.iconSize * 0.62)
        let img = image ?? symbol(symbolName, size: size, color: fg)
        if let img {
            let s = img.size
            let scale = min(1, (rect.height - 4) / max(s.height, 1), (rect.width - 4) / max(s.width, 1))
            let w = s.width * scale, h = s.height * scale
            let r = NSRect(x: (rect.midX - w / 2).rounded(), y: (rect.midY - h / 2).rounded(), width: w, height: h)
            img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
            if let badge {
                drawCapsule(badge, at: NSPoint(x: r.maxX + 6, y: r.maxY + 4), fontSize: max(8, metrics.fontSize - 3),
                            fill: palette.secondary.nsColor, textColor: palette.background.nsColor.withAlphaComponent(1))
            }
        }
    }

    private func desktopCell(_ rowThickness: CGFloat) -> CGFloat { (rowThickness * 0.7).rounded() }

    private func desktopRect(_ i: Int) -> NSRect {
        let cell = desktopCell(metrics.rowThickness)
        let box = min(cell - 4, (vertical ? bounds.width : bounds.height) - 8)
        let along = 2 + CGFloat(i) * cell + (cell - box) / 2
        return vertical
            ? NSRect(x: (bounds.midX - box / 2).rounded(), y: bounds.maxY - along - box, width: box, height: box)
            : NSRect(x: along, y: (bounds.midY - box / 2).rounded(), width: box, height: box)
    }

    /// Index of the desktop under a point in this view's coordinates.
    func desktopIndex(at point: NSPoint) -> Int? {
        desktops.indices.first { desktopRect($0).insetBy(dx: -2, dy: -2).contains(point) }
    }

    private func drawDesktops(color: NSColor) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, metrics.fontSize - 2), weight: .semibold)
        for (i, d) in desktops.enumerated() {
            let r = desktopRect(i)
            let path = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
            if d.current {
                palette.highlight.nsColor.setFill()
                path.fill()
            }
            color.withAlphaComponent(d.current ? 0.9 : 0.45).setStroke()
            path.lineWidth = 1
            path.stroke()
            drawText("\(d.number)", in: r, font: font, color: color, alignment: .center)
        }
    }

    private func drawClock(_ rect: NSRect, color: NSColor) {
        guard let text else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: metrics.fontSize, weight: .medium)
        let small = NSFont.systemFont(ofSize: max(9, metrics.fontSize - 1))
        let twoLines = rect.height >= metrics.fontSize * 2.6 || vertical
        if twoLines, let secondaryText {
            let top = NSRect(x: rect.minX + 2, y: rect.midY, width: rect.width - 4, height: rect.height / 2)
            let bottom = NSRect(x: rect.minX + 2, y: rect.minY, width: rect.width - 4, height: rect.height / 2)
            drawText(text, in: top.offsetBy(dx: 0, dy: -2), font: font, color: color, alignment: .center)
            drawText(secondaryText, in: bottom.offsetBy(dx: 0, dy: 2), font: small, color: palette.secondary.nsColor,
                     alignment: .center)
        } else {
            let full = [secondaryText, text].compactMap { $0 }.joined(separator: "  ")
            drawText(full, in: rect.insetBy(dx: 4, dy: 0), font: font, color: color, alignment: .center)
        }
    }
}
