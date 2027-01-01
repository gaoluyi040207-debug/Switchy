import AppKit
import Testing
@testable import Switchy

/// Opens the real menu window.
@Suite(.serialized) struct PieMenuTests {
    let store: Store
    let pie: PieMenuController

    init() {
        store = Store(file: temporaryFile())
        store.config.sound = .off
        store.config.haptics = false
        let music = MusicController()
        pie = PieMenuController(store: store, music: music, content: MenuContent(store: store, music: music), feedback: Feedback(store: store))
    }

    @Test func opensWithoutTakingFocusFromTheFrontmostApp() async throws {
        let front = try #require(NSWorkspace.shared.frontmostApplication)
        pie.open(.switcher)
        #expect(pie.window.isVisible)
        #expect(pie.model.items.count == MenuContent.runningApps().count)
        #expect(Set(pie.model.items.map(\.id)).count == pie.model.items.count)
        try await Task.sleep(for: .milliseconds(300))
        #expect(pie.window.isKeyWindow)
        #expect(NSWorkspace.shared.frontmostApplication == front && front.isActive)
        #expect(NSWorkspace.shared.menuBarOwningApplication == front)
        pie.close(animated: false)
        #expect(!pie.window.isVisible)
    }

    @Test func excludedAppsAreLeftOut() throws {
        store.config.excludedApps = ["com.apple.finder"]
        pie.open(.switcher)
        #expect(!pie.model.items.isEmpty)
        #expect(!pie.model.items.contains { $0.title == "Finder" })
        pie.close(animated: false)
    }

    @Test func shortcutTogglesInPressModeAndStepsInHoldMode() {
        pie.shortcutPressed(.launcher)
        #expect(pie.isOpen)
        pie.shortcutPressed(.launcher)
        #expect(!pie.isOpen)
        store.config.bindingMode = .hold
        pie.shortcutPressed(.launcher)
        pie.shortcutPressed(.launcher)
        #expect(pie.isOpen)
        #expect(pie.model.target == .item(0))
        pie.close(animated: false)
    }

    @Test func anotherShortcutSwitchesMenus() {
        pie.shortcutPressed(.launcher)
        pie.shortcutPressed(.music)
        #expect(pie.isOpen && pie.kind == .music && pie.model.items.count == 5)
        pie.close(animated: false)
    }

    @Test func keyboard() {
        var opened = false
        pie.onOpenSettings = { opened = true }
        pie.open(.launcher)
        _ = pie.handleKey(code: 48, characters: nil, shift: false)
        #expect(pie.model.target == .item(0))
        _ = pie.handleKey(code: 48, characters: nil, shift: true)
        #expect(pie.model.target == .item(pie.model.items.count - 1))
        _ = pie.handleKey(code: 126, characters: nil, shift: false)
        #expect(pie.model.target == .item(0))
        _ = pie.handleKey(code: 53, characters: nil, shift: false)
        #expect(!pie.isOpen)
        pie.open(.launcher)
        _ = pie.handleKey(code: 43, characters: ",", shift: false)
        #expect(opened && !pie.isOpen)
    }

    @Test func shiftInTheShortcutDoesNotReverseTab() {
        store.config.bindingMode = .hold
        store.config.bindings[.launcher] = KeyCombo(49, [.option, .shift])
        pie.open(.launcher)
        _ = pie.handleKey(code: 48, characters: nil, shift: true)
        #expect(pie.model.target == .item(0))
        pie.close(animated: false)
        store.config.bindingMode = .press
        pie.open(.launcher)
        _ = pie.handleKey(code: 48, characters: nil, shift: true)
        #expect(pie.model.target == .item(pie.model.items.count - 1))
        pie.close(animated: false)
    }

    @Test func confirmRunsTheSelectedItemOnce() {
        pie.open(.launcher)
        var runs = 0
        pie.model.items[0].run = { runs += 1 }
        _ = pie.handleKey(code: 48, characters: nil, shift: false)
        _ = pie.handleKey(code: 36, characters: nil, shift: false)
        #expect(runs == 1 && !pie.isOpen)
    }

    @Test func musicRemoteStaysOpenAfterAControl() {
        pie.open(.music)
        var runs = 0
        pie.model.items[1].run = { runs += 1 }
        pie.pointerMoved(to: offset(60, 10)); pie.pointerMoved(to: offset(60, 100))
        _ = pie.handleKey(code: 36, characters: nil, shift: false)
        #expect(runs == 1 && pie.isOpen)
        pie.close(animated: false)
    }

    @Test func settingsButtonAppearsAfterFiveSeconds() async throws {
        // Clicking elsewhere closes the menu, so a try during which someone used the Mac does not count.
        for _ in 0..<3 {
            pie.open(.launcher)
            try await Task.sleep(for: .seconds(4.5))
            #expect(!pie.model.showsGear)
            try await Task.sleep(for: .seconds(1))
            if pie.isOpen { break }
        }
        #expect(pie.model.showsGear)
        pie.close(animated: false)
    }

    @Test func reopeningDuringTheFadeKeepsTheMenuVisible() async throws {
        pie.open(.launcher)
        pie.close()
        pie.open(.switcher)
        try await Task.sleep(for: .milliseconds(400))
        #expect(pie.isOpen && pie.window.isVisible && pie.window.alphaValue == 1)
        pie.close()
        try await Task.sleep(for: .milliseconds(400))
        #expect(!pie.window.isVisible)
    }

    @Test func centredMenuIsCentred() throws {
        store.config.position = .center
        pie.open(.launcher)
        let area = try #require(NSScreen.main).visibleFrame
        #expect(abs(pie.window.frame.midX - area.midX) <= 1 && abs(pie.window.frame.midY - area.midY) <= 1)
        pie.close(animated: false)
    }

    @Test func openingManyTimesIsReliable() {
        for _ in 0..<50 { pie.open(.switcher); pie.close(animated: false) }
        #expect(!pie.isOpen && !pie.window.isVisible)
    }
}

struct MainMenuTests {
    @Test(arguments: [",", "q", "z", "Z", "x", "c", "v", "a", "w", "m"]) func standardShortcutsExistOnce(key: String) {
        let menu = MainMenu.make(target: AppServices(store: Store(file: temporaryFile())))
        let items = menu.items.compactMap(\.submenu).flatMap(\.items).filter { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == .command }
        #expect(items.count == 1 && items.first?.action != nil)
    }
}
