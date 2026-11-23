import CoreGraphics

/// Decides which CGWindowList entries are real windows that get a tile.
public enum WindowFilter {
    /// Where the window's AX element came from.
    public enum Element { case listed, remote, none }

    /// `spaces` is nil when SkyLight can't be queried.
    public static func keeps(element: Element, isStandard: Bool, isMinimized: Bool, title: String,
                             size: CGSize, spaces: [UInt64]?, activeSpaces: Set<UInt64>, axTrusted: Bool) -> Bool {
        switch element {
        case .listed:
            return isStandard
        case .remote:
            // Ordered-out windows (Electron keeps hidden ones) are on no Space.
            if let spaces, spaces.isEmpty, !isMinimized { return false }
            return isStandard
        case .none:
            // Chrome alone keeps ~200 small helper windows.
            let looksReal = title.isEmpty
                ? size.width >= 200 && size.height >= 150
                : size.width >= 100 && size.height >= 60
            guard let spaces, !spaces.isEmpty, looksReal else { return false }
            // With AX working, current-Space windows always have elements.
            return !axTrusted || activeSpaces.isDisjoint(with: spaces)
        }
    }
}
