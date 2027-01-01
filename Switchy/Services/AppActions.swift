import AppKit

enum AppActions {
    /// Brings an app forward, like clicking it in the Dock: hidden apps are shown, and an app
    /// without a visible window is asked to open or restore one.
    static func switchTo(_ app: NSRunningApplication) {
        guard !app.isTerminated else { return NSSound.beep() }
        if app.isHidden { app.unhide() }
        restoreMinimizedWindow(of: app)
        if hasWindowOnScreen(app), app.activate() { return confirmActive(app) }
        reopen(app)
    }

    /// macOS may ignore an activation request, so check, and ask Launch Services if it did.
    private static func confirmActive(_ app: NSRunningApplication) {
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            if !app.isActive, !app.isTerminated { reopen(app) }
        }
    }

    private static func reopen(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else {
            app.activate()
            return
        }
        launch(url)
    }

    private static func launch(_ url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error { log.error("Could not open \(url.lastPathComponent, privacy: .public): \(error)") }
        }
    }

    static func hasWindowOnScreen(_ app: NSRunningApplication) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains {
            $0[kCGWindowOwnerPID] as? pid_t == app.processIdentifier && $0[kCGWindowLayer] as? Int == 0
        }
    }

    /// Needs the Accessibility permission. Without it, reopening the app usually does the same.
    private static func restoreMinimizedWindow(of app: NSRunningApplication) {
        guard Permissions.canControlApps, app.processIdentifier > 0 else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement], !windows.isEmpty else { return }
        let minimized = windows.filter {
            var flag: CFTypeRef?
            AXUIElementCopyAttributeValue($0, kAXMinimizedAttribute as CFString, &flag)
            return flag as? Bool == true
        }
        if minimized.count == windows.count {
            AXUIElementSetAttributeValue(minimized[0], kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
    }

    static func open(_ url: URL) {
        if url.pathExtension == "app" { return launch(url) }
        NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { log.error("Could not open \(url.lastPathComponent, privacy: .public): \(error)") }
        }
    }

    /// Types a shortcut into `app`, which was frontmost when the menu opened.
    static func press(_ combo: KeyCombo, in app: NSRunningApplication) {
        guard Permissions.canControlApps else { return Permissions.requestControl() }
        let code = combo.resolvedKeyCode
        Task {
            // Give the window server a moment to return keyboard focus to the app.
            try? await Task.sleep(for: .milliseconds(40))
            if !app.isActive {
                app.activate()
                try? await Task.sleep(for: .milliseconds(150))
            }
            guard app.isActive else { return NSSound.beep() }
            let source = CGEventSource(stateID: .privateState)
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown) else { continue }
                event.flags = combo.modifiers.eventFlags.union(event.flags.intersection([.maskSecondaryFn, .maskNumericPad]))
                event.post(tap: .cghidEventTap)
            }
        }
    }
}

enum Permissions {
    /// The Accessibility permission: lets Switchy send shortcuts and restore minimised windows.
    static var canControlApps: Bool { AXIsProcessTrusted() }

    static func requestControl() {
        // The constant is a global variable, which Swift 6 does not consider safe to read.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }
}
