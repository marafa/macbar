/// A Mission Control desktop. Full-screen app spaces are not desktops.
public struct Desktop: Equatable, Sendable {
    public let id: UInt64
    /// 1-based across all displays, matching the "Switch to Desktop N" shortcuts.
    public let number: Int
    public let displayUUID: String

    public init(id: UInt64, number: Int, displayUUID: String) {
        self.id = id
        self.number = number
        self.displayUUID = displayUUID
    }
}

public struct DesktopLayout: Equatable, Sendable {
    public var desktops: [Desktop] = []
    /// Current space per display UUID; may be a full-screen space.
    public var current: [String: UInt64] = [:]

    public init(desktops: [Desktop] = [], current: [String: UInt64] = [:]) {
        self.desktops = desktops
        self.current = current
    }

    /// Parses SLSCopyManagedDisplaySpaces output.
    public init(managedDisplaySpaces displays: [[String: Any]]) {
        var number = 1
        for display in displays {
            let uuid = display["Display Identifier"] as? String ?? ""
            if let cur = (display["Current Space"] as? [String: Any]).flatMap(Self.spaceID) { current[uuid] = cur }
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                guard let id = Self.spaceID(space), (space["type"] as? Int ?? 0) == 0 else { continue }
                desktops.append(Desktop(id: id, number: number, displayUUID: uuid))
                number += 1
            }
        }
    }

    private static func spaceID(_ space: [String: Any]) -> UInt64? {
        (space["id64"] as? UInt64) ?? (space["id64"] as? Int).map(UInt64.init)
            ?? (space["ManagedSpaceID"] as? Int).map(UInt64.init)
    }

    /// Desktops on one display. With a single display entry ("Displays have separate
    /// Spaces" off), every screen shares it.
    public func desktops(onDisplay uuid: String?) -> [Desktop] {
        let displays = Set(desktops.map(\.displayUUID))
        if displays.count <= 1 { return desktops }
        return desktops.filter { $0.displayUUID == uuid }
    }

    public func currentSpace(onDisplay uuid: String?) -> UInt64? {
        if let uuid, let id = current[uuid] { return id }
        return current.count == 1 ? current.values.first : nil
    }

    /// Signed number of one-desktop steps (positive = right) from the display's current desktop.
    public func steps(to target: Desktop) -> Int? {
        let row = desktops(onDisplay: target.displayUUID)
        guard let to = row.firstIndex(of: target),
              let cur = currentSpace(onDisplay: target.displayUUID),
              let from = row.firstIndex(where: { $0.id == cur }) else { return nil }
        return to - from
    }
}
