import AppKit
import Carbon.HIToolbox
import Testing
@testable import Switchy

/// Sends real events through the app's event queue.
@Suite(.serialized) struct InputTests {
    let store: Store
    let pie: PieMenuController

    init() {
        store = Store(file: temporaryFile())
        store.config.sound = .off
        store.config.haptics = false
        store.config.position = .center
        let music = MusicController()
        pie = PieMenuController(store: store, music: music, content: MenuContent(store: store, music: music), feedback: Feedback(store: store))
    }

    func sendHotKey(_ kind: MenuKind, pressed: Bool) {
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(pressed ? kEventHotKeyPressed : kEventHotKeyReleased), 0, 0, &event)
        var id = EventHotKeyID(signature: 0x5357_4348, id: UInt32(MenuKind.allCases.firstIndex(of: kind)!))
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(event, GetEventDispatcherTarget())
    }

    @Test func hotKeyEventsReachTheRightMenu() {
        let keys = HotKeyCenter()
        var log: [String] = []
        keys.onPress = { log.append("+\($0)") }
        keys.onRelease = { log.append("-\($0)") }
        keys.start([.music: KeyCombo(kVK_F18, [.control, .option, .shift])])
        sendHotKey(.music, pressed: true)
        sendHotKey(.music, pressed: false)
        sendHotKey(.switcher, pressed: true)
        #expect(log == ["+music", "-music", "+switcher"])
        keys.start([:])
    }

    func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) async throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: pie.window.windowNumber, context: nil, characters: characters,
                                                  charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        NSApp.postEvent(event, atStart: false)
        try await Task.sleep(for: .milliseconds(60))
    }

    /// Chinese and Japanese keyboards type a full-width comma.
    @Test(arguments: [",", "，", "、"]) func commaKeyOpensSettingsOnAnyKeyboard(character: String) async throws {
        try #require(KeyboardLayout.character(for: 43) == ",")
        var opened = false
        pie.onOpenSettings = { opened = true }
        pie.open(.launcher)
        try await key(43, character)
        #expect(opened && !pie.isOpen)
        pie.close(animated: false)
    }

    @Test func keyboardEventsDriveTheMenu() async throws {
        pie.open(.launcher)
        try await key(48, "\t")
        #expect(pie.model.target == .item(0))
        try await key(48, "\t", .option)   // Option is still down in Hold Keys mode
        #expect(pie.model.target == .item(1))
        try await key(48, "\u{19}", .shift)
        #expect(pie.model.target == .item(0))
        try await key(53, "\u{1b}")
        #expect(!pie.isOpen)
    }

    @Test func holdModeReleasesWhenTheModifiersAreUp() async throws {
        // No key is really down here, so the menu must close by itself, choosing nothing.
        store.config.bindingMode = .hold
        pie.shortcutPressed(.launcher)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!pie.isOpen)
    }

    @Test func shortcutWithoutModifiersWaitsForItsRelease() async throws {
        store.config.bindingMode = .hold
        store.config.bindings[.launcher] = KeyCombo(kVK_F13, [])
        pie.shortcutPressed(.launcher)
        try await Task.sleep(for: .milliseconds(200))
        #expect(pie.isOpen)
        pie.shortcutReleased(.launcher)
        #expect(!pie.isOpen)
    }
}
