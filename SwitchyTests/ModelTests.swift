import AppKit
import AVFAudio
import Carbon.HIToolbox
import Foundation
import Testing
@testable import Switchy

func temporaryFile(_ name: String = "config.json") -> URL {
    URL.temporaryDirectory.appending(path: "switchy-tests-\(UUID().uuidString)/\(name)")
}

struct ConfigTests {
    @Test func settingsSurviveARestart() {
        let file = temporaryFile()
        let store = Store(file: file)
        store.config.bindingMode = .hold
        store.config.sound = .playful
        store.config.bindings[.music] = nil
        store.config.excludedApps = ["com.example.app"]
        store.config.launcher.append(LaunchItem(url: URL(filePath: "/Applications")))
        store.save()
        #expect(Store(file: file).config == store.config)
    }

    @Test func changesAreSavedWithoutAskingTo() async throws {
        let file = temporaryFile()
        let store = Store(file: file)
        store.config.position = .center
        try await Task.sleep(for: .seconds(1))
        #expect(Store(file: file).config.position == .center)
    }

    @Test func unknownAndMissingValuesFallBack() throws {
        let json = #"{"appearance":"purple","haptics":false,"future":1}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        #expect(config.appearance == .system)
        #expect(config.haptics == false)
        #expect(config.bindings == Config.defaultBindings)
    }

    @Test func damagedFileIsKeptAside() throws {
        let file = temporaryFile()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        #expect(Store(file: file).config.bindings == Config.defaultBindings)
        let kept = file.deletingLastPathComponent().appending(path: "config.damaged.json")
        #expect(try String(contentsOf: kept, encoding: .utf8) == "not json")
    }

    @Test func launcherFollowsAMovedFile() throws {
        let first = temporaryFile("a.txt"), second = first.deletingLastPathComponent().appending(path: "b.txt")
        try FileManager.default.createDirectory(at: first.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: first)
        let item = LaunchItem(url: first)
        try FileManager.default.moveItem(at: first, to: second)
        #expect(item.url?.lastPathComponent == "b.txt")
        try FileManager.default.removeItem(at: second)
        #expect(item.url == nil)
        #expect(MenuContent.title(of: item) == "a (missing)")
    }

    @Test func reordering() {
        var items = ["a", "b", "c"].map { ShortcutItem(name: $0, symbol: "star", combo: KeyCombo(0, [])) }
        let ids = items.map(\.id)
        items.move(ids[0], onto: ids[2]); #expect(items.map(\.name) == ["b", "c", "a"])
        items.move(ids[0], onto: ids[1]); #expect(items.map(\.name) == ["a", "b", "c"])
        items.move(UUID(), onto: ids[1]); #expect(items.map(\.name) == ["a", "b", "c"])
    }
}

struct ShortcutFileTests {
    let app = AppShortcuts(bundleID: "a.b", name: "App", shortcuts: [ShortcutItem(name: "Save", symbol: "star", combo: KeyCombo(kVK_ANSI_S, .command, "s"))])

    @Test func roundTrip() throws {
        #expect(try ShortcutFile.decode(ShortcutFile(apps: [app]).encoded()).apps == [app])
    }

    @Test func importReplacesOnlyTheSameApp() {
        let other = AppShortcuts(bundleID: "c.d", name: "Other", shortcuts: [])
        let old = AppShortcuts(bundleID: "a.b", name: "App", shortcuts: [])
        let merged = ShortcutFile(apps: [app]).merged(into: [old, other])
        #expect(merged.map(\.bundleID) == ["a.b", "c.d"])
        #expect(merged[0].shortcuts.map(\.name) == ["Save"])
    }

    @Test(arguments: ["", "[]", #"{"format":"other","version":1}"#, #"{"format":"switchy-shortcuts","version":2,"apps":[]}"#,
                      #"{"format":"switchy-shortcuts","version":1,"apps":[]}"#, #"{"format":"switchy-shortcuts","version":1,"apps":[{"x":1}]}"#])
    func badFilesAreRejected(text: String) {
        #expect(throws: ShortcutFileError.self) { try ShortcutFile.decode(Data(text.utf8)) }
    }
}

struct KeyComboTests {
    @Test func display() {
        #expect(KeyCombo(kVK_Delete, [.shift, .command]).display == "⇧⌘⌫")
        #expect(KeyCombo(kVK_ANSI_L, [.option, .command], "l").display == "⌥⌘L")
        #expect(KeyCombo(kVK_F5, []).display == "F5")
    }

    @Test func globalShortcutsNeedAModifier() {
        #expect(!KeyCombo(kVK_ANSI_A, []).isUsableAsGlobalShortcut)
        #expect(!KeyCombo(kVK_ANSI_A, .shift).isUsableAsGlobalShortcut)
        #expect(KeyCombo(kVK_ANSI_A, .option).isUsableAsGlobalShortcut)
        #expect(KeyCombo(kVK_F13, []).isUsableAsGlobalShortcut)
    }

    @Test func charactersFindTheirKey() throws {
        for character in ["a", "z", "1", ","] {
            let code = try #require(KeyboardLayout.keyCode(for: character))
            #expect(KeyboardLayout.character(for: code) == character)
            // A combination recorded on another layout, where this character was on a different key.
            #expect(KeyCombo(kVK_ANSI_Keypad0, .command, character).resolvedKeyCode == code)
        }
    }

    @Test(arguments: zip(MenuKind.allCases, ["⌃⌥S", "⌃⌥L", "⌃⌥C", "⌃⌥M"])) func defaultShortcutIsTheFirstLetter(kind: MenuKind, keys: String) throws {
        let combo = try #require(Config.defaultBindings[kind])
        #expect(combo.display == keys)
        #expect(combo.isUsableAsGlobalShortcut)
        #expect(Config().owner(of: combo, except: kind) == nil)
        #expect(!HotKeyCenter.isUsedBySystem(combo))
    }

    @Test func aShortcutHasOneOwner() {
        let config = Config()
        // The recorded character does not matter, only the keys do.
        #expect(config.owner(of: KeyCombo(kVK_ANSI_M, [.control, .option]), except: .switcher) == .music)
        #expect(config.owner(of: KeyCombo(kVK_ANSI_M, [.control, .option]), except: .music) == nil)
        #expect(config.owner(of: KeyCombo(kVK_ANSI_M, .option), except: .switcher) == nil)
    }
}

@Suite(.serialized) struct HotKeyTests {
    @Test func registersAndReportsDuplicates() {
        let center = HotKeyCenter()
        let combo = KeyCombo(kVK_F19, [.control, .option, .shift])
        center.start([.switcher: combo, .music: combo])
        #expect(center.problems == [.music: .usedBySwitchy(.switcher)])
        center.start([.switcher: combo])
        #expect(center.problems.isEmpty)
        center.start([:])
    }

    @Test func freeShortcutIsNotReportedAsUsedByTheSystem() {
        #expect(!HotKeyCenter.isUsedBySystem(KeyCombo(kVK_F19, [.control, .option, .shift])))
    }
}

struct ResourceTests {
    @Test func symbolSearch() {
        #expect(SymbolLibrary.all.count > 4000)
        #expect(SymbolLibrary.all.first?.first?.isNumber == false)
        #expect(SymbolLibrary.search("trash").contains("trash.fill"))
        #expect(SymbolLibrary.search("TRASH circle").contains("trash.circle"))
        #expect(SymbolLibrary.search("qqqq").isEmpty)
    }

    @Test func everyDefaultSymbolExists() {
        let names = Config.defaultController.flatMap(\.shortcuts).map(\.symbol) + MenuKind.allCases.map(\.symbol) + MusicCommand.allCases.map(\.symbol)
        for name in names { #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)") }
    }

    @Test(arguments: [Feedback.Sound.opened, .tick, .note(0), .note(14), .note(40), .committed])
    func soundsArePlayable(sound: Feedback.Sound) throws {
        #expect(try AVAudioPlayer(data: Feedback.wave(for: sound)).duration > 0.02)
    }

    @Test func playfulNotesRise() {
        let notes = (0..<15).map(Feedback.frequency)
        #expect(notes == notes.sorted() && Set(notes).count == 15)
    }

    @Test func calendarAndClockAreDrawnLive() {
        #expect(IconCache.liveIcon(forFile: "/System/Applications/Calendar.app/") != nil)
        #expect(IconCache.liveIcon(forFile: "/System/Applications/Clock.app") != nil)
        #expect(IconCache.liveIcon(forFile: "/System/Applications/Mail.app") == nil)
    }
}
