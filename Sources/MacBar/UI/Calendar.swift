import AppKit
import Combine
import EventKit
import MacBarCore
import SwiftUI

struct UpcomingEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let allDay: Bool
    let color: Color
}

final class CalendarModel: ObservableObject {
    @Published var month = Date()
    @Published var events: [UpcomingEvent] = []
    @Published var eventDays: Set<DateComponents> = []
    @Published var timepiece: LoadedTimepiece?
    var showEvents = true
    private let store = EKEventStore()

    func reset() {
        month = Date()
        reload()
    }

    func shift(months: Int) {
        month = MonthGrid.shift(month, months: months, calendar: .current)
        reload()
    }

    func reload() {
        guard showEvents, EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            events = []
            eventDays = []
            return
        }
        let cal = Calendar.current
        let now = Date()
        let upcoming = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(7 * 86400), calendars: nil)
        events = store.events(matching: upcoming)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(6)
            .map { UpcomingEvent(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "Untitled",
                                 start: $0.startDate, allDay: $0.isAllDay, color: Color(nsColor: $0.calendar.color)) }

        let grid = MonthGrid.containing(month, calendar: cal, today: now)
        guard let first = grid.days.first?.date, let last = grid.days.last?.date,
              let end = cal.date(byAdding: .day, value: 1, to: last) else { return }
        let monthPredicate = store.predicateForEvents(withStart: first, end: end, calendars: nil)
        eventDays = Set(store.events(matching: monthPredicate).map {
            cal.dateComponents([.year, .month, .day], from: $0.startDate)
        })
    }

    func loadTimepiece(named name: String) {
        timepiece = name.isEmpty ? nil : LoadedTimepiece.load(name: name)
    }
}

struct LoadedTimepiece: Equatable {
    let spec: TimepieceSpec
    let face: NSImage
    let hour: NSImage?
    let minute: NSImage?
    let second: NSImage?

    static var directory: URL { SettingsStore.supportDirectory.appendingPathComponent("Timepieces") }

    static func available() -> [String] {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return items.filter {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0)
                .appendingPathComponent("Timepiece.plist").path)
        }.sorted()
    }

    static func load(name: String) -> LoadedTimepiece? {
        let folder = directory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("Timepiece.plist")),
              let spec = try? TimepieceSpec.load(plist: data),
              let face = NSImage(contentsOf: folder.appendingPathComponent(spec.face)) else { return nil }
        func image(_ name: String?) -> NSImage? { name.flatMap { NSImage(contentsOf: folder.appendingPathComponent($0)) } }
        return LoadedTimepiece(spec: spec, face: face, hour: image(spec.hourHand), minute: image(spec.minuteHand),
                               second: image(spec.secondHand))
    }
}

struct TimepieceView: View {
    let timepiece: LoadedTimepiece?
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let angles = HandAngles.at(context.date, calendar: .current)
            if let tp = timepiece {
                ZStack {
                    Image(nsImage: tp.face).resizable()
                    hand(tp.hour, angles.hour)
                    hand(tp.minute, angles.minute)
                    hand(tp.second, angles.second)
                }
                .frame(width: size, height: size)
            } else {
                builtIn(angles)
            }
        }
    }

    @ViewBuilder private func hand(_ image: NSImage?, _ angle: Double) -> some View {
        if let image { Image(nsImage: image).resizable().rotationEffect(.radians(angle)) }
    }

    private func builtIn(_ a: HandAngles) -> some View {
        Canvas { ctx, sz in
            let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let r = min(sz.width, sz.height) / 2 - 2
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                     with: .color(Color(nsColor: .textBackgroundColor)))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                       with: .color(.secondary), lineWidth: 1)
            for i in 0..<12 {
                let t = Double(i) / 12 * 2 * .pi
                let inner = i % 3 == 0 ? r * 0.8 : r * 0.88
                var p = Path()
                p.move(to: CGPoint(x: c.x + sin(t) * inner, y: c.y - cos(t) * inner))
                p.addLine(to: CGPoint(x: c.x + sin(t) * r * 0.95, y: c.y - cos(t) * r * 0.95))
                ctx.stroke(p, with: .color(.primary), lineWidth: i % 3 == 0 ? 2 : 1)
            }
            func drawHand(_ angle: Double, _ length: CGFloat, _ width: CGFloat, _ color: Color) {
                var p = Path()
                p.move(to: c)
                p.addLine(to: CGPoint(x: c.x + sin(angle) * length, y: c.y - cos(angle) * length))
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            drawHand(a.hour, r * 0.5, 3, .primary)
            drawHand(a.minute, r * 0.75, 2, .primary)
            drawHand(a.second, r * 0.85, 1, .red)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)), with: .color(.red))
        }
        .frame(width: size, height: size)
    }
}

struct CalendarView: View {
    @ObservedObject var model: CalendarModel
    var openCalendarApp: () -> Void

    private let cal = Calendar.current

    var body: some View {
        let grid = MonthGrid.containing(model.month, calendar: cal, today: Date())
        VStack(alignment: .leading, spacing: 10) {
            if !model.events.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Upcoming").font(.caption).foregroundStyle(.secondary)
                    ForEach(model.events) { e in
                        HStack(spacing: 6) {
                            Circle().fill(e.color).frame(width: 7, height: 7)
                            Text(e.title).lineLimit(1)
                            Spacer()
                            Text(e.allDay ? e.start.formatted(.dateTime.weekday(.abbreviated))
                                          : e.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
                Divider()
            }
            HStack(alignment: .top, spacing: 14) {
                TimepieceView(timepiece: model.timepiece, size: 120)
                VStack(spacing: 6) {
                    HStack {
                        Button { model.shift(months: -1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.borderless)
                        Spacer()
                        Button(grid.firstOfMonth.formatted(.dateTime.month(.wide).year())) { openCalendarApp() }
                            .buttonStyle(.borderless).font(.headline)
                        Spacer()
                        Button { model.shift(months: 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.borderless)
                    }
                    let columns = Array(repeating: GridItem(.fixed(26), spacing: 2), count: 7)
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(Array(grid.weekdaySymbols.enumerated()), id: \.offset) { _, s in
                            Text(s).font(.caption2).foregroundStyle(.secondary)
                        }
                        ForEach(Array(grid.days.enumerated()), id: \.offset) { _, d in
                            dayCell(d)
                        }
                    }
                }
                .frame(width: 7 * 28)
            }
            Text("← → month   ↑ ↓ year").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 360)
    }

    private func dayCell(_ d: MonthGrid.Day) -> some View {
        let hasEvent = model.eventDays.contains(cal.dateComponents([.year, .month, .day], from: d.date))
        return VStack(spacing: 1) {
            Text("\(d.day)")
                .font(.system(size: 12, weight: d.isToday ? .bold : .regular).monospacedDigit())
                .foregroundStyle(d.isToday ? Color.white : d.inMonth ? Color.primary : Color.secondary.opacity(0.6))
                .frame(width: 22, height: 18)
                .background(Circle().fill(d.isToday ? Color.accentColor : .clear).frame(width: 22, height: 22))
            Circle().fill(hasEvent ? Color.secondary : .clear).frame(width: 3, height: 3)
        }
    }
}

/// Key-capable but non-activating, so arrow keys work without stealing activation.
final class CalendarPanel: NSPanel {
    let model = CalendarModel()
    var onExit: (() -> Void)?
    var openCalendarApp: () -> Void = {}

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 300),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        let host = NSHostingView(rootView: CalendarView(model: model, openCalendarApp: { [weak self] in
            self?.openCalendarApp()
        }))
        let effect = TrackingEffectView()
        effect.material = .popover
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        effect.onExit = { [weak self] in self?.onExit?() }
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        contentView = effect
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: model.shift(months: -1)
        case 124: model.shift(months: 1)
        case 125: model.shift(months: 12)
        case 126: model.shift(months: -12)
        case 53: orderOut(nil)
        default: super.keyDown(with: event)
        }
    }

    var containsMouse: Bool { isVisible && frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) }

    func show(anchor: NSView, edge: BarEdge) {
        guard let anchorWindow = anchor.window else { return }
        model.reset()
        let size = contentView?.fittingSize ?? NSSize(width: 360, height: 300)
        let anchorRect = anchorWindow.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        var origin: NSPoint
        switch edge {
        case .bottom: origin = NSPoint(x: anchorRect.maxX - size.width, y: anchorWindow.frame.maxY + 6)
        case .top: origin = NSPoint(x: anchorRect.maxX - size.width, y: anchorWindow.frame.minY - 6 - size.height)
        case .left: origin = NSPoint(x: anchorWindow.frame.maxX + 6, y: anchorRect.midY - size.height / 2)
        case .right: origin = NSPoint(x: anchorWindow.frame.minX - 6 - size.width, y: anchorRect.midY - size.height / 2)
        }
        if let screen = anchorWindow.screen?.frame {
            origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
            origin.y = min(max(origin.y, screen.minY + 4), screen.maxY - size.height - 4)
        }
        setFrame(NSRect(origin: origin, size: size), display: true)
        makeKeyAndOrderFront(nil)
    }
}

final class TrackingEffectView: NSVisualEffectView {
    var onExit: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseExited(with event: NSEvent) { onExit?() }
}

enum CalendarApp {
    static func open() {
        let url = URL(string: "webcal://")!
        let app = NSWorkspace.shared.urlForApplication(toOpen: url)
            ?? URL(fileURLWithPath: "/System/Applications/Calendar.app")
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
}
