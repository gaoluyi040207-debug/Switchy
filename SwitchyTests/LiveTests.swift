import AppKit
import Testing
@testable import Switchy

/// These bring other apps to the front, so they run only when asked:
/// TEST_RUNNER_SWITCHY_LIVE=1 xcodebuild test … -only-testing:SwitchyTests/LiveTests
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SWITCHY_LIVE"] != nil)) struct LiveTests {
    func waitUntil(_ condition: () -> Bool) async -> Double? {
        let start = Date.now
        while Date.now.timeIntervalSince(start) < 4 {
            if condition() { return Date.now.timeIntervalSince(start) * 1000 }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }

    func running(_ id: String) -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: id).first }
    var front: String? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }

    @Test func switchingAndLaunching() async throws {
        let previous = NSWorkspace.shared.frontmostApplication
        let id = "com.apple.calculator"
        let wasRunning = running(id) != nil

        AppActions.open(URL(filePath: "/System/Applications/Calculator.app"))
        print("LIVE launch ms:", try #require(await waitUntil { front == id }))
        let app = try #require(running(id))

        AppActions.switchTo(try #require(running("com.apple.finder")))
        print("LIVE to Finder ms:", try #require(await waitUntil { front == "com.apple.finder" }))
        AppActions.switchTo(app)
        print("LIVE visible app ms:", try #require(await waitUntil { front == id }))

        app.hide()
        _ = await waitUntil { app.isHidden }
        AppActions.switchTo(try #require(running("com.apple.finder")))
        _ = await waitUntil { front == "com.apple.finder" }
        print("LIVE hidden pid:", running(id)?.processIdentifier ?? 0)
        AppActions.switchTo(try #require(running(id)))
        print("LIVE hidden app ms:", try #require(await waitUntil { front == id && running(id)?.isHidden == false }))

        if !wasRunning { app.terminate() }
        previous?.activate()
        AppActions.open(try #require(previous?.bundleURL))
    }

    @Test func openingIsFast() async throws {
        let store = Store(file: temporaryFile())
        store.config.sound = .off
        let music = MusicController()
        let pie = PieMenuController(store: store, music: music, content: MenuContent(store: store, music: music), feedback: Feedback(store: store))
        pie.prepare()
        try await Task.sleep(for: .milliseconds(300))
        var times: [Double] = []
        for _ in 0..<10 {
            let start = ContinuousClock.now
            pie.open(.switcher)
            CATransaction.flush()
            times.append((ContinuousClock.now - start) / .milliseconds(1))
            try await Task.sleep(for: .milliseconds(80))
            pie.close(animated: false)
        }
        print("LIVE open ms:", times.map { ($0 * 10).rounded() / 10 })
        #expect(times.sorted()[5] < 60)   // the typical time; single ones depend on what else the Mac is doing
    }

    /// Changes each setting of the running player and puts it back.
    @Test(.timeLimit(.minutes(1)), arguments: PlayerID.allCases) func musicPlayer(player: PlayerID) async throws {
        guard running(player.bundleID) != nil else { print("LIVE", player, "is not running"); return }
        let bridge = PlayerBridge()
        let before = try await bridge.state(of: player)
        print("LIVE", player, before.title.isEmpty ? "no track" : "has track", before)
        // Without a song there is nothing to control.
        guard !before.title.isEmpty else { return }
        for command in [MusicCommand.shuffle, .repeatMode, .playPause] {
            // A busy player can take seconds. Sending a command again before the last one arrives would leave the setting changed.
            var last = before
            repeat {
                try await bridge.perform(command, on: player)
                let sent = last
                for _ in 0..<100 where last == sent {
                    try await Task.sleep(for: .milliseconds(100))
                    last = try await bridge.state(of: player)
                }
                try #require(last != sent, "\(command) had no effect")
            } while last != before
        }
        let music = MusicController()
        music.start(player)
        print("LIVE artwork ms:", await waitUntil { music.artwork != nil } ?? -1)
        music.stop()
    }

    // MARK: With the Accessibility permission

    func post(_ code: CGKeyCode, _ isDown: Bool, _ flags: CGEventFlags = []) {
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: isDown)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    func movePointer(to point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    struct SomeoneIsUsingTheMac: Error {}
    static var lastRealInput = Date.distantPast

    /// Simulated keys go to whichever app is in front, so they are only sent while nobody uses the Mac.
    /// A try stops at the first real input, and does not count.
    func whileIdle(_ attempt: () async throws -> Bool) async throws -> Bool {
        func note(_ event: NSEvent) { if event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == 0 { Self.lastRealInput = .now } }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .keyDown, .flagsChanged, .leftMouseDown, .leftMouseDragged, .scrollWheel]
        let monitors = [NSEvent.addGlobalMonitorForEvents(matching: mask) { note($0) }, NSEvent.addLocalMonitorForEvents(matching: mask) { note($0); return $0 }]
        defer { monitors.compactMap(\.self).forEach(NSEvent.removeMonitor) }
        Self.lastRealInput = .now
        let deadline = Date.now + 40
        while true {
            while Date.now.timeIntervalSince(Self.lastRealInput) < 4 {
                guard Date.now < deadline else { throw SomeoneIsUsingTheMac() }
                try await Task.sleep(for: .milliseconds(50))
            }
            let start = Date.now
            do {
                if try await attempt() { return true }
            } catch is SomeoneIsUsingTheMac {}
            if Self.lastRealInput < start { return false }
            print("LIVE stopped, the Mac is in use")
        }
    }

    func press(_ code: Int, _ flags: CGEventFlags = []) async throws {
        guard Date.now.timeIntervalSince(Self.lastRealInput) > 3 else { throw SomeoneIsUsingTheMac() }
        post(CGKeyCode(code), true, flags); post(CGKeyCode(code), false, flags)
        try await Task.sleep(for: .milliseconds(120))
    }

    /// Presses every shortcut on the (simulated) keyboard, in both modes.
    /// Quit the installed Switchy first, because it answers to the same shortcuts.
    @Test(.enabled(if: AXIsProcessTrusted()), arguments: MenuKind.allCases) func everyShortcut(kind: MenuKind) async throws {
        try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "dev.switchy.Switchy").count == 1, "Quit the installed Switchy first")
        #expect(try await whileIdle {
            let failures = try await failedChecks(of: kind)
            print("LIVE", Config.defaultBindings[kind]?.display ?? "-", kind, "failed checks:", failures)
            return failures.isEmpty
        })
    }

    func failedChecks(of kind: MenuKind) async throws -> [String] {
        let app = AppServices(store: Store(file: temporaryFile()))
        app.store.config.hasSeenWelcome = true
        app.store.config.position = .center
        app.store.config.player = .spotify
        let front = try #require(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        app.store.config.controller.append(AppShortcuts(bundleID: front, name: "Front", shortcuts: Config.defaultController[0].shortcuts))
        var runs: [String] = []
        func replaceActions() { for index in app.pie.model.items.indices { app.pie.model.items[index].run = { runs.append("\(index)") } } }
        var failures: [String] = []
        func check(_ passed: Bool, _ name: String) { if !passed { failures.append(name) } }
        app.start()
        // Swapped the moment a menu opens, so the real actions can never run.
        app.hotKeys.onPress = { app.pie.shortcutPressed($0); replaceActions() }
        defer { app.store.config.bindings = [:]; app.pie.close(animated: false); post(58, false, .maskControl); post(59, false) }
        try await Task.sleep(for: .milliseconds(400))
        let keys: CGEventFlags = [.maskControl, .maskAlternate]
        let code = Int(try #require(Config.defaultBindings[kind]).keyCode)
        check(app.hotKeys.problems.isEmpty, "registers")

        // Press Keys: opens, and the same shortcut closes.
        try await press(code, keys)
        check(await waitUntil { app.pie.isOpen && app.pie.kind == kind } != nil, "opens and closes")
        try await press(code, keys)
        check(await waitUntil { !app.pie.isOpen } != nil, "opens and closes")

        // Keys inside the menu.
        try await press(code, keys)
        guard await waitUntil({ app.pie.isOpen }) != nil else { return failures + ["stays open"] }
        let last = app.pie.model.items.count - 1
        try #require(last > 0)
        if kind != .switcher {   // the Switcher starts from the current app
            try await press(48); check(app.pie.model.selectedItem == 0, "Tab")
            try await press(48, .maskShift); check(app.pie.model.selectedItem == last, "Shift-Tab")
        }
        try await press(126, .maskSecondaryFn); try await press(126, .maskSecondaryFn)
        for _ in 0..<app.pie.model.items.count { try await press(126, .maskSecondaryFn) }
        check(app.pie.model.selectedItem == 0, "up")
        try await press(124, .maskSecondaryFn); check(app.pie.model.selectedItem == 1, "right")
        try await press(123, .maskSecondaryFn); check(app.pie.model.selectedItem != 1, "left")
        try await press(125, .maskSecondaryFn); check(app.pie.model.selectedItem != 0 || last < 2, "down")
        try await press(53); check(await waitUntil { !app.pie.isOpen } != nil, "Esc")
        for confirm in [36, 49] {
            try await press(code, keys)
            guard await waitUntil({ app.pie.isOpen }) != nil else { return failures + ["stays open"] }
            runs = []
            try await press(48)
            _ = await waitUntil { app.pie.model.selectedItem != nil }
            try await press(confirm)
            _ = await waitUntil { !runs.isEmpty }
            check(runs.count == 1, "Return and Space choose")
            if kind == .music { try await press(53) }   // the music menu stays open
            check(await waitUntil { !app.pie.isOpen } != nil, "closes after choosing")
        }
        var openedSettings = false
        app.pie.onOpenSettings = { openedSettings = true }
        try await press(code, keys); try await press(43)
        check(await waitUntil { openedSettings && !app.pie.isOpen } != nil, "comma")

        // Hold Keys: stays open while held, the letter and Tab step, letting go chooses.
        app.store.config.bindingMode = .hold
        post(59, true, .maskControl); post(58, true, keys)
        try await press(code, keys)
        guard await waitUntil({ app.pie.isOpen && app.pie.kind == kind }) != nil else { return failures + ["stays open"] }
        runs = []
        try await press(48, keys)
        let first = app.pie.model.selectedItem
        try await press(code, keys)
        check(first != nil && app.pie.model.selectedItem != first, "letter steps")
        let chosen = app.pie.model.selectedItem
        post(58, false, .maskControl); post(59, false)
        try await Task.sleep(for: .milliseconds(200))
        check(!app.pie.isOpen && runs == [chosen.map(String.init) ?? "none"], "letting go")
        return failures
    }

    func flickToFinder(_ app: AppServices) async throws -> Bool {
        defer { post(58, false, .maskControl); post(59, false) }
        post(59, true, .maskControl); post(58, true, [.maskControl, .maskAlternate])
        post(38, true, [.maskControl, .maskAlternate])
        guard let time = await waitUntil({ app.pie.isOpen }) else { return false }
        print("LIVE real shortcut ms:", time)
        post(38, false, [.maskControl, .maskAlternate])
        let finder = try #require(app.pie.model.items.firstIndex { $0.title == "Finder" })
        let angle = app.pie.model.layout.slices[finder].mid
        let frame = app.pie.window.frame, height = NSScreen.screens[0].frame.height
        for distance in [10.0, 60, 100, 220] {
            movePointer(to: CGPoint(x: frame.midX + distance * sin(angle), y: height - frame.midY - distance * cos(angle)))
            try await Task.sleep(for: .milliseconds(30))
        }
        guard app.pie.model.target == .item(finder) else { return false }
        post(58, false, .maskControl); post(59, false)
        guard let release = await waitUntil({ front == "com.apple.finder" }) else { return false }
        print("LIVE release to Finder ms:", release)
        return true
    }

    /// Holds the real shortcut, flicks the pointer to a slice, lets go, and expects that app in front.
    @Test(.enabled(if: AXIsProcessTrusted())) func holdFlickAndRelease() async throws {
        let previous = try #require(NSWorkspace.shared.frontmostApplication?.bundleURL)
        let app = AppServices(store: Store(file: temporaryFile()))
        app.store.config.hasSeenWelcome = true
        app.store.config.bindingMode = .hold
        app.store.config.position = .center
        app.store.config.bindings = [.switcher: KeyCombo(38, [.control, .option])]
        app.start()
        try await Task.sleep(for: .milliseconds(500))
        #expect(try await whileIdle { try await flickToFinder(app) })
        #expect(await waitUntil { !app.pie.isOpen } != nil)   // Finder may already have been in front
        app.store.config.bindings = [:]
        AppActions.open(previous)
    }

    /// Presses ⌘N in TextEdit through the Controller and expects a new window.
    @Test(.enabled(if: AXIsProcessTrusted())) func controllerSendsShortcuts() async throws {
        let id = "com.apple.TextEdit"
        try #require(running(id) == nil, "Quit TextEdit first, so that no document is at risk")
        let previous = try #require(NSWorkspace.shared.frontmostApplication?.bundleURL)
        AppActions.open(URL(filePath: "/System/Applications/TextEdit.app"))
        defer {
            running(id)?.forceTerminate()
            AppActions.open(previous)
        }
        _ = try #require(await waitUntil { front == id })
        try await Task.sleep(for: .milliseconds(700))
        let app = try #require(running(id))
        func windows() -> Int {
            let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[CFString: Any]] ?? []
            return all.count { $0[kCGWindowOwnerPID] as? pid_t == app.processIdentifier && $0[kCGWindowLayer] as? Int == 0 && ($0[kCGWindowIsOnscreen] as? Bool ?? false) }
        }
        let store = Store(file: temporaryFile())
        store.config.controller = [AppShortcuts(bundleID: id, name: "TextEdit", shortcuts: [ShortcutItem(name: "New", symbol: "plus", combo: KeyCombo(45, .command, "n"))])]
        let music = MusicController()
        let pie = PieMenuController(store: store, music: music, content: MenuContent(store: store, music: music), feedback: Feedback(store: store))
        let before = windows()
        pie.open(.controller)
        #expect(pie.model.items.map(\.title) == ["New"])
        _ = pie.handleKey(code: 48, characters: nil, shift: false)
        _ = pie.handleKey(code: 36, characters: nil, shift: false)
        let time = await waitUntil { windows() > before }
        print("LIVE shortcut to new window ms:", time ?? -1)
        #expect(time != nil)
    }
}
