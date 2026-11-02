import Foundation

public protocol Orderable {
    var orderID: String { get }
    var orderName: String { get }
    var orderLaunchDate: Date { get }
    var orderTieBreaker: Int { get }
}

public enum Ordering {
    public static func sort<T: Orderable>(_ items: [T], by order: AppOrder, manual: [String]) -> [T] {
        let byLaunch: (T, T) -> Bool = { a, b in
            a.orderLaunchDate != b.orderLaunchDate
                ? a.orderLaunchDate < b.orderLaunchDate
                : a.orderTieBreaker < b.orderTieBreaker
        }
        switch order {
        case .launch:
            return items.sorted(by: byLaunch)
        case .alphabetical:
            return items.sorted { a, b in
                let result = a.orderName.localizedStandardCompare(b.orderName)
                return result == .orderedSame ? byLaunch(a, b) : result == .orderedAscending
            }
        case .manual:
            var index: [String: Int] = [:]
            for (i, id) in manual.enumerated() where index[id] == nil { index[id] = i }
            return items.sorted { a, b in
                switch (index[a.orderID], index[b.orderID]) {
                case let (x?, y?): return x != y ? x < y : byLaunch(a, b)
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): return byLaunch(a, b)
                }
            }
        }
    }

    /// Moves `id` so it sits just before `beforeID` (or at the end when nil), seeding the
    /// manual list with the currently displayed order first.
    public static func move(_ id: String, before beforeID: String?, displayed: [String], manual: [String]) -> [String] {
        var list = manual
        for item in displayed where !list.contains(item) { list.append(item) }
        list.removeAll { $0 == id }
        if let beforeID, let i = list.firstIndex(of: beforeID) {
            list.insert(id, at: i)
        } else {
            list.append(id)
        }
        return list
    }
}
