public enum PointerButton: Sendable {
    case left, right, middle
}

public struct ClickModifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shift = ClickModifiers(rawValue: 1 << 0)
    public static let control = ClickModifiers(rawValue: 1 << 1)
    public static let option = ClickModifiers(rawValue: 1 << 2)
    public static let command = ClickModifiers(rawValue: 1 << 3)
}

public enum ClickTarget: Equatable, Sendable {
    case app(windowCount: Int, isActive: Bool, isGrouped: Bool)
    case window(isFocused: Bool)
    case bar
}

public enum TileAction: Equatable, Sendable {
    case activateApp
    case hideApp
    case raiseWindow
    case minimizeWindow
    case showGroupMenu
    case showInFinder
    case toggleHidden
    case showOnly
    case quitApp
    case forceRelaunch
    case closeWindow
    case contextMenu
    case toggleAutoHide
    case none
}

public struct ClickPolicy: Sendable {
    public var clickingActiveAppHidesIt: Bool
    public var groupClick: GroupClick
    public init(clickingActiveAppHidesIt: Bool, groupClick: GroupClick) {
        self.clickingActiveAppHidesIt = clickingActiveAppHidesIt
        self.groupClick = groupClick
    }
}

public enum ClickRouting {
    public static func action(button: PointerButton, modifiers: ClickModifiers,
                              target: ClickTarget, policy: ClickPolicy) -> TileAction {
        if case .bar = target {
            switch button {
            case .middle: return .toggleAutoHide
            case .right: return .contextMenu
            case .left: return modifiers.contains(.control) ? .contextMenu : .none
            }
        }

        switch button {
        case .right:
            return .contextMenu
        case .middle:
            if case .window = target { return .closeWindow }
            return .quitApp
        case .left:
            break
        }

        if modifiers.contains(.control) { return .contextMenu }
        if modifiers.contains(.shift) && modifiers.contains(.command) { return .forceRelaunch }
        if modifiers.contains(.shift) { return .quitApp }
        if modifiers.contains(.option) && modifiers.contains(.command) { return .showOnly }
        if modifiers.contains(.option) { return .toggleHidden }
        if modifiers.contains(.command) { return .showInFinder }

        switch target {
        case let .app(windowCount, isActive, isGrouped):
            if isGrouped && windowCount >= 1 {
                switch policy.groupClick {
                case .list: return .showGroupMenu
                case .smart where windowCount > 1: return .showGroupMenu
                case .smart: return isActive && policy.clickingActiveAppHidesIt ? .hideApp : .raiseWindow
                case .activate: break
                }
            }
            return isActive && policy.clickingActiveAppHidesIt ? .hideApp : .activateApp
        case let .window(isFocused):
            return isFocused && policy.clickingActiveAppHidesIt ? .minimizeWindow : .raiseWindow
        case .bar:
            return .none
        }
    }
}
