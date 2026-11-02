import AppKit
import ApplicationServices

enum WindowActions {
    static var model: AppsModel?

    // MARK: Apps

    static func activate(_ app: AppInfo) {
        guard let running = app.runningApplication else { return }
        if running.isHidden { running.unhide() }
        // Cooperative activation refuses requests from background apps; AX frontmost does not.
        let element = AXUIElement.app(app.pid)
        if !element.set(kAXFrontmostAttribute, kCFBooleanTrue) || app.windows.isEmpty {
            reopen(app)
        }
    }

    /// Like clicking a Dock icon: activates and asks the app to reopen a window when it has none.
    static func reopen(_ app: AppInfo) {
        guard let url = app.bundleURL else { app.runningApplication?.activate(); return }
        launch(url)
    }

    static func launch(_ url: URL, opening files: [URL] = []) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if files.isEmpty {
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        } else {
            NSWorkspace.shared.open(files, withApplicationAt: url, configuration: config)
        }
    }

    static func hide(_ app: AppInfo) { app.runningApplication?.hide() }

    static func toggleHidden(_ app: AppInfo) {
        guard let running = app.runningApplication else { return }
        if running.isHidden { running.unhide(); activate(app) } else { running.hide() }
    }

    static func showOnly(_ app: AppInfo) {
        activate(app)
        for other in NSWorkspace.shared.runningApplications
        where other.activationPolicy == .regular && other.processIdentifier != app.pid
            && other.processIdentifier != getpid() {
            other.hide()
        }
    }

    /// Quits every instance, since instances of one app share a tile.
    static func quit(_ app: AppInfo) {
        guard !app.bundleID.isEmpty else { app.runningApplication?.terminate(); return }
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).forEach { $0.terminate() }
    }

    static func forceQuit(_ app: AppInfo) { app.runningApplication?.forceTerminate() }

    static func forceRelaunch(_ app: AppInfo) {
        guard let running = app.runningApplication, let url = app.bundleURL else { return }
        running.forceTerminate()
        var observation: NSKeyValueObservation?
        observation = running.observe(\.isTerminated, options: [.initial, .new]) { r, _ in
            guard r.isTerminated else { return }
            DispatchQueue.main.async { launch(url) }
            observation?.invalidate()
            observation = nil
        }
    }

    static func showInFinder(_ app: AppInfo, window: WindowInfo? = nil) {
        if let doc = window?.documentURL, doc.isFileURL {
            NSWorkspace.shared.activateFileViewerSelecting([doc])
        } else if let url = app.bundleURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: Windows

    static func raise(_ window: WindowInfo, of app: AppInfo) {
        let pid = window.pid
        if let running = NSRunningApplication(processIdentifier: pid), running.isHidden { running.unhide() }
        let element = model?.axElement(for: window.id)
        if let element, element.isMinimized { element.set(kAXMinimizedAttribute, kCFBooleanFalse) }
        // Switches Space when the window lives elsewhere.
        let madeFront = Private.makeFront(pid: pid, window: window.id)
        if let element {
            element.perform(kAXRaiseAction)
            element.set(kAXMainAttribute, kCFBooleanTrue)
            AXUIElement.app(pid).set(kAXFrontmostAttribute, kCFBooleanTrue)
        } else if !madeFront {
            activate(app)
        }
    }

    static func minimize(_ window: WindowInfo) {
        model?.axElement(for: window.id)?.set(kAXMinimizedAttribute, kCFBooleanTrue)
    }

    static func toggleMinimized(_ window: WindowInfo, of app: AppInfo) {
        if window.isMinimized { raise(window, of: app) } else { minimize(window) }
    }

    static func close(_ window: WindowInfo) {
        guard let element = model?.axElement(for: window.id),
              let button: AXUIElement = element.attribute(kAXCloseButtonAttribute) else { return }
        button.perform(kAXPressAction)
    }

    static func zoom(_ window: WindowInfo) {
        guard let element = model?.axElement(for: window.id),
              let button: AXUIElement = element.attribute(kAXZoomButtonAttribute) else { return }
        button.perform(kAXPressAction)
    }

    static func toggleFullScreen(_ window: WindowInfo) {
        guard let element = model?.axElement(for: window.id) else { return }
        let current = (element.attribute("AXFullScreen") as NSNumber?)?.boolValue ?? false
        element.set("AXFullScreen", current ? kCFBooleanFalse : kCFBooleanTrue)
    }
}
