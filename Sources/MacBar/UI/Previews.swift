import AppKit
import MacBarCore
import ScreenCaptureKit

/// Live window thumbnails shown while hovering a tile.
final class PreviewController {
    private let panel = PreviewPanel()
    private var thumbs: [PreviewThumbView] = []
    private var refreshTimer: Timer?
    private var shareable: (content: SCShareableContent, at: Date)?
    private var app: AppInfo?
    private(set) var windowIDs: [CGWindowID] = []
    var onMouseExit: (() -> Void)?

    var isVisible: Bool { panel.isVisible }
    var containsMouse: Bool { panel.isVisible && panel.frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) }

    init() {
        panel.onExit = { [weak self] in self?.onMouseExit?() }
    }

    func show(app: AppInfo, windows: [WindowInfo], anchor: NSView, edge: BarEdge, palette: Palette) {
        guard !windows.isEmpty, let anchorWindow = anchor.window else { hide(); return }
        let sameTarget = self.app?.id == app.id && windowIDs == windows.map(\.id) && panel.isVisible
        self.app = app
        windowIDs = windows.map(\.id)
        if !sameTarget { rebuild(app: app, windows: windows, palette: palette) }

        let vertical = edge.isVertical
        let gap: CGFloat = 8
        var size = NSSize.zero
        for t in thumbs {
            let s = t.fittingSize
            if vertical {
                size.width = max(size.width, s.width); size.height += s.height + gap
            } else {
                size.width += s.width + gap; size.height = max(size.height, s.height)
            }
        }
        if vertical { size.height += gap; size.width += gap * 2 } else { size.width += gap; size.height += gap * 2 }
        var offset: CGFloat = gap
        for t in thumbs {
            let s = t.fittingSize
            t.frame = vertical
                ? NSRect(x: gap, y: size.height - offset - s.height, width: s.width, height: s.height)
                : NSRect(x: offset, y: gap, width: s.width, height: s.height)
            offset += (vertical ? s.height : s.width) + gap
        }

        let anchorRect = anchorWindow.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        var origin: NSPoint
        switch edge {
        case .bottom: origin = NSPoint(x: anchorRect.midX - size.width / 2, y: anchorWindow.frame.maxY + 6)
        case .top: origin = NSPoint(x: anchorRect.midX - size.width / 2, y: anchorWindow.frame.minY - 6 - size.height)
        case .left: origin = NSPoint(x: anchorWindow.frame.maxX + 6, y: anchorRect.midY - size.height / 2)
        case .right: origin = NSPoint(x: anchorWindow.frame.minX - 6 - size.width, y: anchorRect.midY - size.height / 2)
        }
        if let screen = anchorWindow.screen?.frame {
            origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
            origin.y = min(max(origin.y, screen.minY + 4), screen.maxY - size.height - 4)
        }
        panel.backgroundView.palette = palette
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
        if refreshTimer == nil {
            capture()
            refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.capture() }
        }
    }

    func hide() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        panel.orderOut(nil)
        app = nil
        windowIDs = []
    }

    private func rebuild(app: AppInfo, windows: [WindowInfo], palette: Palette) {
        thumbs.forEach { $0.removeFromSuperview() }
        thumbs = windows.map { w in
            let t = PreviewThumbView(window: w, app: app, palette: palette)
            t.onClick = { [weak self] button, event in
                if button == .middle || event.modifierFlags.contains(.shift) {
                    WindowActions.close(w)
                } else {
                    WindowActions.raise(w, of: app)
                    self?.hide()
                }
            }
            t.onClose = { WindowActions.close(w) }
            panel.backgroundView.addSubview(t)
            return t
        }
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func capture() {
        guard CGPreflightScreenCaptureAccess() else { return }
        let ids = windowIDs
        let cached = shareable.flatMap { Date().timeIntervalSince($0.at) < 3 ? $0.content : nil }
        Task { [weak self] in
            guard let self else { return }
            let content: SCShareableContent
            if let cached {
                content = cached
            } else {
                guard let fresh = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                else { return }
                content = fresh
                await MainActor.run { self.shareable = (fresh, Date()) }
            }
            for id in ids {
                guard let scWindow = content.windows.first(where: { $0.windowID == id }) else { continue }
                let config = SCStreamConfiguration()
                let scale = 2.0
                let maxSide = 260.0 * scale
                let f = scWindow.frame
                let ratio = min(maxSide / max(f.width, 1), maxSide / max(f.height, 1), scale)
                config.width = max(Int(f.width * ratio), 1)
                config.height = max(Int(f.height * ratio), 1)
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                let filter = SCContentFilter(desktopIndependentWindow: scWindow)
                guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                else { continue }
                await MainActor.run {
                    self.thumbs.first { $0.windowID == id }?.image = NSImage(cgImage: image, size: .zero)
                }
            }
        }
    }
}

final class PreviewPanel: NSPanel {
    let backgroundView = PreviewBackground()
    var onExit: (() -> Void)? {
        get { backgroundView.onExit }
        set { backgroundView.onExit = newValue }
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        contentView = backgroundView
    }

    override var canBecomeKey: Bool { false }
}

final class PreviewBackground: NSView {
    var palette = defaultPalette { didSet { updateLayer() } }
    var onExit: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        var bg = palette.background
        bg.a = max(bg.a, 0.92)
        layer?.backgroundColor = bg.nsColor.cgColor
        layer?.borderColor = palette.foreground.nsColor.withAlphaComponent(0.15).cgColor
        layer?.borderWidth = 0.5
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseExited(with event: NSEvent) { onExit?() }
}

final class PreviewThumbView: BarItemView {
    let windowID: CGWindowID
    private let windowInfo: WindowInfo
    private let app: AppInfo
    var image: NSImage? { didSet { needsDisplay = true } }
    var onClose: (() -> Void)?
    private static let titleHeight: CGFloat = 20

    init(window: WindowInfo, app: AppInfo, palette: Palette) {
        windowInfo = window
        self.app = app
        windowID = window.id
        super.init(frame: .zero)
        self.palette = palette
        toolTip = window.title
    }

    required init?(coder: NSCoder) { fatalError() }

    override var fittingSize: NSSize {
        let maxW: CGFloat = 220, maxH: CGFloat = 140
        let f = windowInfo.cgFrame
        let hasImage = CGPreflightScreenCaptureAccess()
        guard hasImage, f.width > 0, f.height > 0 else { return NSSize(width: maxW, height: Self.titleHeight + 8) }
        let ratio = min(maxW / f.width, maxH / f.height)
        return NSSize(width: max((f.width * ratio).rounded(), 120), height: (f.height * ratio).rounded() + Self.titleHeight + 8)
    }

    private var closeRect: NSRect {
        NSRect(x: bounds.maxX - 20, y: bounds.maxY - Self.titleHeight + 2, width: 16, height: 16)
    }

    override func mouseUp(with event: NSEvent) {
        if closeRect.contains(convert(event.locationInWindow, from: nil)) {
            onClose?()
            return
        }
        super.mouseUp(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds
        if isHovered { drawHighlight(rect, color: palette.highlight.nsColor.withAlphaComponent(palette.highlight.a * 0.7)) }
        let titleRect = NSRect(x: rect.minX + 24, y: rect.maxY - Self.titleHeight, width: rect.width - 48,
                               height: Self.titleHeight)
        IconProvider.icon(for: app).draw(in: NSRect(x: rect.minX + 4, y: titleRect.minY + 2, width: 16, height: 16))
        drawText(windowInfo.title.isEmpty ? app.name : windowInfo.title, in: titleRect, font: .systemFont(ofSize: 11),
                 color: palette.foreground.nsColor)
        if isHovered, let x = symbol("xmark.circle.fill", size: 13, color: palette.secondary.nsColor) {
            x.draw(in: closeRect)
        }
        let imageArea = NSRect(x: rect.minX + 4, y: rect.minY + 4, width: rect.width - 8,
                               height: rect.height - Self.titleHeight - 8)
        guard imageArea.height > 4, let image, image.size.width > 0 else { return }
        let ratio = min(imageArea.width / image.size.width, imageArea.height / image.size.height)
        let w = image.size.width * ratio, h = image.size.height * ratio
        let r = NSRect(x: imageArea.midX - w / 2, y: imageArea.midY - h / 2, width: w, height: h)
        image.draw(in: r, from: .zero, operation: .sourceOver, fraction: windowInfo.isMinimized ? 0.5 : 1)
    }
}
