import AppKit
import ApplicationServices

/// Private SkyLight / HIServices calls, resolved at runtime so a missing symbol
/// disables one feature instead of crashing at launch.
enum Private {
    private static let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let login = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY)

    private static func symbol<T>(_ name: String, in handle: UnsafeMutableRawPointer?) -> T? {
        guard let p = dlsym(handle ?? defaultHandle, name) ?? dlsym(defaultHandle, name) else { return nil }
        return unsafeBitCast(p, to: T.self)
    }

    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias SpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias DisplayCurrentSpaceFn = @convention(c) (Int32, CFString) -> UInt64
    private typealias ManagedDisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias RemoteTokenFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private typealias LockFn = @convention(c) () -> Int32
    private typealias GetPSNFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError

    private static let getWindowFn: GetWindowFn? = symbol("_AXUIElementGetWindow", in: nil)
    private static let mainConnectionFn: MainConnectionFn? = symbol("SLSMainConnectionID", in: skyLight)
        ?? symbol("CGSMainConnectionID", in: nil)
    private static let spacesForWindowsFn: SpacesForWindowsFn? = symbol("SLSCopySpacesForWindows", in: skyLight)
        ?? symbol("CGSCopySpacesForWindows", in: nil)
    private static let displayCurrentSpaceFn: DisplayCurrentSpaceFn? = symbol("SLSManagedDisplayGetCurrentSpace", in: skyLight)
        ?? symbol("CGSManagedDisplayGetCurrentSpace", in: nil)
    private static let managedDisplaySpacesFn: ManagedDisplaySpacesFn? = symbol("SLSCopyManagedDisplaySpaces", in: skyLight)
        ?? symbol("CGSCopyManagedDisplaySpaces", in: nil)
    private static let remoteTokenFn: RemoteTokenFn? = symbol("_AXUIElementCreateWithRemoteToken", in: nil)
    private static let lockFn: LockFn? = symbol("SACLockScreenImmediate", in: login)
    private static let getPSNFn: GetPSNFn? = symbol("GetProcessForPID", in: nil)
    private static let setFrontFn: SetFrontFn? = symbol("_SLPSSetFrontProcessWithOptions", in: skyLight)

    static var connection: Int32? { mainConnectionFn?() }

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let fn = getWindowFn else { return nil }
        var id: CGWindowID = 0
        return fn(element, &id) == .success && id != 0 ? id : nil
    }

    /// Spaces (all kinds) a window lives on; empty when unknown.
    static func spaces(for window: CGWindowID) -> [UInt64] {
        guard let fn = spacesForWindowsFn, let cid = connection else { return [] }
        let ids = [NSNumber(value: window)] as CFArray
        guard let result = fn(cid, 0x7, ids)?.takeRetainedValue() as? [NSNumber] else { return [] }
        return result.map(\.uint64Value)
    }

    static func currentSpace(displayUUID: String) -> UInt64? {
        guard let fn = displayCurrentSpaceFn, let cid = connection else { return nil }
        let id = fn(cid, displayUUID as CFString)
        return id == 0 ? nil : id
    }

    struct SpaceInfo { let id: UInt64; let number: Int; let displayUUID: String }

    /// User spaces in Mission Control order, numbered from 1 across displays.
    static func allSpaces() -> [SpaceInfo] {
        guard let fn = managedDisplaySpacesFn, let cid = connection,
              let displays = fn(cid)?.takeRetainedValue() as? [[String: Any]] else { return [] }
        var result: [SpaceInfo] = []
        var number = 1
        for display in displays {
            let uuid = display["Display Identifier"] as? String ?? ""
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                guard let id = (space["id64"] as? NSNumber)?.uint64Value ?? (space["ManagedSpaceID"] as? NSNumber)?.uint64Value
                else { continue }
                result.append(SpaceInfo(id: id, number: number, displayUUID: uuid))
                number += 1
            }
        }
        return result
    }

    /// AX elements for windows on other Spaces, which kAXWindows does not return.
    /// Brute-forces remote element tokens for the process.
    static func remoteWindowElements(pid: pid_t) -> [CGWindowID: AXUIElement] {
        guard let fn = remoteTokenFn else { return [:] }
        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: Int32(pid)) { Data($0) })
        token.replaceSubrange(4..<8, with: withUnsafeBytes(of: Int32(0)) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f_636f)) { Data($0) })
        var found: [CGWindowID: AXUIElement] = [:]
        for elementID: UInt64 in 0..<1000 {
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID) { Data($0) })
            guard let element = fn(token as CFData)?.takeRetainedValue() else { continue }
            let subrole: String? = element.attribute(kAXSubroleAttribute)
            guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole,
                  let wid = windowID(of: element) else { continue }
            found[wid] = element
        }
        return found
    }

    @discardableResult
    static func lockScreen() -> Bool {
        guard let fn = lockFn else { return false }
        _ = fn()
        return true
    }

    /// Brings a specific window forward, switching Spaces when needed.
    @discardableResult
    static func makeFront(pid: pid_t, window: CGWindowID) -> Bool {
        guard let getPSN = getPSNFn, let setFront = setFrontFn else { return false }
        var psn = ProcessSerialNumber()
        guard getPSN(pid, &psn) == noErr else { return false }
        return setFront(&psn, window, 0x200) == .success
    }
}
