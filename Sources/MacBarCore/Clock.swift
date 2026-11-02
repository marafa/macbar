import Foundation

/// A custom timepiece: a folder in ~/Library/Application Support/MacBar/Timepieces
/// holding Timepiece.plist plus PNG images.
public struct TimepieceSpec: Codable, Equatable, Sendable {
    public var name: String
    public var face: String
    public var hourHand: String?
    public var minuteHand: String?
    public var secondHand: String?
    /// Points; images are drawn scaled to a square of this size.
    public var size: Double?

    enum CodingKeys: String, CodingKey {
        case name = "Name", face = "Face", hourHand = "HourHand"
        case minuteHand = "MinuteHand", secondHand = "SecondHand", size = "Size"
    }

    public init(name: String, face: String, hourHand: String? = nil, minuteHand: String? = nil,
                secondHand: String? = nil, size: Double? = nil) {
        self.name = name; self.face = face; self.hourHand = hourHand
        self.minuteHand = minuteHand; self.secondHand = secondHand; self.size = size
    }

    public static func load(plist data: Data) throws -> TimepieceSpec {
        try PropertyListDecoder().decode(TimepieceSpec.self, from: data)
    }
}

/// Hand angles in radians, clockwise from 12 o'clock.
public struct HandAngles: Equatable, Sendable {
    public let hour: Double, minute: Double, second: Double

    public static func at(_ date: Date, calendar: Calendar) -> HandAngles {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        let h = Double((c.hour ?? 0) % 12), m = Double(c.minute ?? 0), s = Double(c.second ?? 0)
        let full = 2 * Double.pi
        return HandAngles(hour: (h + m / 60) / 12 * full,
                          minute: (m + s / 60) / 60 * full,
                          second: s / 60 * full)
    }
}

public struct MonthGrid: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let date: Date
        public let day: Int
        public let inMonth: Bool
        public let isToday: Bool
    }

    public let firstOfMonth: Date
    /// Always 6 weeks x 7 days.
    public let days: [Day]
    public let weekdaySymbols: [String]

    public static func containing(_ date: Date, calendar: Calendar, today: Date) -> MonthGrid {
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        let weekday = calendar.component(.weekday, from: first)
        let lead = (weekday - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -lead, to: first) ?? first
        let month = calendar.component(.month, from: first)
        var days: [Day] = []
        for i in 0..<42 {
            let d = calendar.date(byAdding: .day, value: i, to: start) ?? start
            days.append(Day(date: d, day: calendar.component(.day, from: d),
                            inMonth: calendar.component(.month, from: d) == month,
                            isToday: calendar.isDate(d, inSameDayAs: today)))
        }
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let offset = calendar.firstWeekday - 1
        let ordered = Array(symbols[offset...] + symbols[..<offset])
        return MonthGrid(firstOfMonth: first, days: days, weekdaySymbols: ordered)
    }

    public static func shift(_ date: Date, months: Int, calendar: Calendar) -> Date {
        calendar.date(byAdding: .month, value: months, to: date) ?? date
    }
}
