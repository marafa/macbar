import CoreGraphics

public struct TileMetrics: Equatable, Sendable {
    /// Cross-axis size of one row.
    public let rowThickness: CGFloat
    public let iconSize: CGFloat
    public let fontSize: CGFloat

    public init(rowThickness: CGFloat, iconSize: CGFloat, fontSize: CGFloat) {
        self.rowThickness = rowThickness; self.iconSize = iconSize; self.fontSize = fontSize
    }

    public static let small = TileMetrics(rowThickness: 30, iconSize: 20, fontSize: 11)
    public static let medium = TileMetrics(rowThickness: 38, iconSize: 26, fontSize: 12)
    public static let large = TileMetrics(rowThickness: 46, iconSize: 32, fontSize: 13)
    public static let huge = TileMetrics(rowThickness: 64, iconSize: 48, fontSize: 15)

    public static func forSize(_ size: BarSize, custom: Double, primaryScreenWidth: CGFloat) -> TileMetrics {
        switch size {
        case .automatic: return primaryScreenWidth >= 1600 ? .large : .small
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .huge: return .huge
        case .custom:
            let t = CGFloat(min(max(custom, 0), 1))
            func lerp(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (a + (b - a) * t).rounded() }
            return TileMetrics(rowThickness: lerp(small.rowThickness, huge.rowThickness),
                               iconSize: lerp(small.iconSize, huge.iconSize),
                               fontSize: lerp(small.fontSize, huge.fontSize))
        }
    }

    /// Inverse of the custom size: the 0...1 value that gives this row thickness.
    public static func customValue(forRowThickness thickness: CGFloat) -> Double {
        let t = (thickness - small.rowThickness) / (huge.rowThickness - small.rowThickness)
        return Double(min(max(t, 0), 1))
    }

    /// Main-axis length of a tile.
    public func preferredTileLength(showTitles: Bool, vertical: Bool) -> CGFloat {
        if vertical || !showTitles { return rowThickness }
        return (rowThickness * 4.6).rounded()
    }

    public func minimumTileLength(showTitles: Bool, vertical: Bool) -> CGFloat {
        if vertical || !showTitles { return rowThickness }
        return (rowThickness * 1.9).rounded()
    }

    /// Cross-axis size of one row (a column on vertical bars).
    public func lineThickness(showTitles: Bool, vertical: Bool) -> CGFloat {
        if vertical && showTitles { return (rowThickness * 5).rounded() }
        return rowThickness
    }
}

public struct EdgeOffsets: Equatable, Sendable {
    public var top: CGFloat, right: CGFloat, bottom: CGFloat, left: CGFloat
    public init(top: CGFloat = 0, right: CGFloat = 0, bottom: CGFloat = 0, left: CGFloat = 0) {
        self.top = top; self.right = right; self.bottom = bottom; self.left = left
    }
}

public enum BarGeometry {
    /// Main-axis span the bar may occupy, in AppKit screen coordinates (origin bottom-left).
    public static func span(screen: CGRect, menuBarInset: CGFloat, edge: BarEdge,
                            pinStart: Bool, pinEnd: Bool, offsets: EdgeOffsets) -> (min: CGFloat, max: CGFloat) {
        if edge.isVertical {
            let top = screen.maxY - menuBarInset - (pinStart ? offsets.top : 0)
            let bottom = screen.minY + (pinEnd ? offsets.bottom : 0)
            return (bottom, top)
        }
        let left = screen.minX + (pinStart ? offsets.left : 0)
        let right = screen.maxX - (pinEnd ? offsets.right : 0)
        return (left, right)
    }

    public static func frame(screen: CGRect, menuBarInset: CGFloat, edge: BarEdge,
                             pinStart: Bool, pinEnd: Bool, offsets: EdgeOffsets,
                             contentLength: CGFloat, thickness: CGFloat) -> CGRect {
        let s = span(screen: screen, menuBarInset: menuBarInset, edge: edge,
                     pinStart: pinStart, pinEnd: pinEnd, offsets: offsets)
        let available = max(s.max - s.min, 0)
        let length = (pinStart && pinEnd) ? available : min(contentLength, available)

        // Position along the main axis. Start is left/top, end is right/bottom.
        let mainOrigin: CGFloat
        if pinStart && !pinEnd {
            mainOrigin = edge.isVertical ? s.max - length : s.min
        } else if pinEnd && !pinStart {
            mainOrigin = edge.isVertical ? s.min : s.max - length
        } else {
            mainOrigin = (s.min + (available - length) / 2).rounded()
        }

        switch edge {
        case .bottom:
            return CGRect(x: mainOrigin, y: screen.minY + offsets.bottom, width: length, height: thickness)
        case .top:
            return CGRect(x: mainOrigin, y: screen.maxY - menuBarInset - offsets.top - thickness,
                          width: length, height: thickness)
        case .left:
            return CGRect(x: screen.minX + offsets.left, y: mainOrigin, width: thickness, height: length)
        case .right:
            return CGRect(x: screen.maxX - offsets.right - thickness, y: mainOrigin, width: thickness, height: length)
        }
    }
}

public struct GroupCandidate: Equatable, Sendable {
    public let id: String
    public let windowCount: Int
    public init(id: String, windowCount: Int) { self.id = id; self.windowCount = windowCount }
}

public enum Grouping {
    /// Number of tiles an app occupies when not grouped.
    public static func tileCount(windowCount: Int) -> Int { max(windowCount, 1) }

    /// IDs of apps whose windows collapse into a single tile. `forced` apps are always grouped
    /// and count as one tile when deciding what else to group.
    public static func groupedIDs(_ items: [GroupCandidate], mode: WindowGrouping, capacity: Int,
                                  forced: Set<String> = []) -> Set<String> {
        guard forced.isEmpty else {
            let adjusted = items.map { forced.contains($0.id) ? GroupCandidate(id: $0.id, windowCount: min($0.windowCount, 1)) : $0 }
            return groupedIDs(adjusted, mode: mode, capacity: capacity).union(forced.intersection(Set(items.map(\.id))))
        }
        switch mode {
        case .never: return []
        case .always: return Set(items.map(\.id))
        case .automatic:
            var total = items.reduce(0) { $0 + tileCount(windowCount: $1.windowCount) }
            guard total > capacity else { return [] }
            var grouped = Set<String>()
            let candidates = items.enumerated()
                .filter { $0.element.windowCount > 1 }
                .sorted { a, b in
                    a.element.windowCount != b.element.windowCount
                        ? a.element.windowCount > b.element.windowCount
                        : a.offset < b.offset
                }
            for (_, item) in candidates {
                grouped.insert(item.id)
                total -= item.windowCount - 1
                if total <= capacity { break }
            }
            return grouped
        }
    }

    public static func capacity(rows: Int, available: CGFloat, minimumTileLength: CGFloat) -> Int {
        guard minimumTileLength > 0 else { return 0 }
        return max(rows, 1) * max(1, Int(available / minimumTileLength))
    }

    public static func tilesPerLine(count: Int, rows: Int) -> Int {
        guard count > 0 else { return 0 }
        let r = max(rows, 1)
        return (count + r - 1) / r
    }

    /// Shrinks tiles from `preferred` toward `minimum` so `count` tiles fit across `rows`.
    public static func tileLength(count: Int, rows: Int, available: CGFloat,
                                  preferred: CGFloat, minimum: CGFloat) -> CGFloat {
        let perLine = tilesPerLine(count: count, rows: rows)
        guard perLine > 0 else { return preferred }
        return max(minimum, min(preferred, (available / CGFloat(perLine)).rounded(.down)))
    }

    /// Row-major grid position: fills line 0 first.
    public static func gridPosition(index: Int, count: Int, rows: Int) -> (line: Int, slot: Int) {
        let perLine = max(tilesPerLine(count: count, rows: rows), 1)
        return (index / perLine, index % perLine)
    }

    /// Rows the bar should use after dragging its inner edge to `thickness`.
    public static func rows(forDraggedThickness thickness: CGFloat, lineThickness: CGFloat, padding: CGFloat) -> Int {
        guard lineThickness > 0 else { return 1 }
        let raw = ((thickness - padding) / lineThickness).rounded()
        return min(max(Int(raw), 1), 5)
    }
}
