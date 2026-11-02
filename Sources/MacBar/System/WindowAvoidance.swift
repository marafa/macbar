import AppKit
import ApplicationServices
import MacBarCore

/// macOS lets only the Dock reserve screen space, so windows that slide under the bar are
/// moved (or shrunk, when moving isn't enough) to sit beside it.
final class WindowAvoidance {
    struct BarArea {
        let frame: NSRect
        let edge: BarEdge
        let screen: NSScreen
    }

    private var lastAttempt: [CGWindowID: (frame: CGRect, at: Date)] = [:]

    func enforce(apps: [AppInfo], bars: [BarArea], model: AppsModel) {
        // Leave windows alone while the user is dragging or resizing them.
        guard NSEvent.pressedMouseButtons == 0, !bars.isEmpty else { return }
        let now = Date()
        var live = Set<CGWindowID>()
        for app in apps where !app.isHidden {
            for w in app.windows where !w.isMinimized && w.isOnScreen {
                live.insert(w.id)
                let frame = w.appKitFrame
                guard let bar = bars.first(where: { $0.frame.intersects(frame) }),
                      let target = Self.clearFrame(frame, bar: bar), target != frame else { continue }
                // The app refused last time (fixed size, own constraints): back off.
                if let last = lastAttempt[w.id], last.frame == w.cgFrame, now.timeIntervalSince(last.at) < 60 { continue }
                guard let element = model.axElement(for: w.id) else { continue }
                if (element.attribute("AXFullScreen") as NSNumber?)?.boolValue == true { continue }
                lastAttempt[w.id] = (w.cgFrame, now)
                Self.apply(target, to: element)
            }
        }
        lastAttempt = lastAttempt.filter { live.contains($0.key) }
    }

    /// Frame that keeps `frame` out of the bar: moved first, then shrunk if it doesn't fit.
    static func clearFrame(_ frame: NSRect, bar: BarArea) -> NSRect? {
        let area = bar.screen.visibleFrame
        var r = frame
        switch bar.edge {
        case .bottom:
            let limit = bar.frame.maxY
            guard r.minY < limit else { return nil }
            r.origin.y = limit
            r.size.height = min(r.height, area.maxY - limit)
        case .top:
            let limit = bar.frame.minY
            guard r.maxY > limit else { return nil }
            r.size.height = min(r.height, limit - area.minY)
            r.origin.y = limit - r.height
        case .left:
            let limit = bar.frame.maxX
            guard r.minX < limit else { return nil }
            r.origin.x = limit
            r.size.width = min(r.width, area.maxX - limit)
        case .right:
            let limit = bar.frame.minX
            guard r.maxX > limit else { return nil }
            r.size.width = min(r.width, limit - area.minX)
            r.origin.x = limit - r.width
        }
        return r.width > 50 && r.height > 50 ? r : nil
    }

    private static func apply(_ frame: NSRect, to element: AXUIElement) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var position = CGPoint(x: frame.minX, y: primaryHeight - frame.maxY)
        var size = CGSize(width: frame.width, height: frame.height)
        guard let pos = AXValueCreate(.cgPoint, &position), let sz = AXValueCreate(.cgSize, &size) else { return }
        // Position, size, position: some apps clamp size against the old origin.
        element.set(kAXPositionAttribute, pos)
        element.set(kAXSizeAttribute, sz)
        element.set(kAXPositionAttribute, pos)
    }
}
