import Foundation

/// NSAppleScript is not thread-safe; every script runs on this one serial queue.
enum AppleScriptRunner {
    static let queue = DispatchQueue(label: "com.marafa.macbar.applescript", qos: .utility)

    /// Call only from `queue`.
    static func runOnQueue(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    static func run(_ source: String, completion: ((NSAppleEventDescriptor?) -> Void)? = nil) {
        queue.async {
            let result = runOnQueue(source)
            if let completion { DispatchQueue.main.async { completion(result) } }
        }
    }
}
