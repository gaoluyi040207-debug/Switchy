import Carbon.HIToolbox
import Foundation

nonisolated enum MenuKind: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Sendable {
    case switcher, launcher, controller, music
    var id: Self { self }

    var title: String {
        switch self {
        case .switcher: "Switcher"
        case .launcher: "Launcher"
        case .controller: "Controller"
        case .music: "Music"
        }
    }

    var symbol: String {
        switch self {
        case .switcher: "arrow.triangle.2.circlepath"
        case .launcher: "paperplane.fill"
        case .controller: "keyboard"
        case .music: "music.note"
        }
    }

    var caption: String {
        switch self {
        case .switcher: "Jump to any app that is running."
        case .launcher: "Open your favourite apps, folders and files."
        case .controller: "Control the frontmost app through its keyboard shortcuts."
        case .music: "See what is playing and control your music player."
        }
    }
}

nonisolated enum Appearance: String, Codable, CaseIterable, Sendable { case system, light, dark }
nonisolated enum BindingMode: String, Codable, CaseIterable, Sendable { case press, hold }
nonisolated enum MenuPosition: String, Codable, CaseIterable, Sendable { case pointer, center }
nonisolated enum SoundMode: String, Codable, CaseIterable, Sendable { case off, standard, playful }

nonisolated enum PlayerID: String, Codable, CaseIterable, Sendable {
    case appleMusic, spotify, doppler

    var name: String {
        switch self {
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        case .doppler: "Doppler"
        }
    }

    var bundleID: String {
        switch self {
        case .appleMusic: "com.apple.Music"
        case .spotify: "com.spotify.client"
        case .doppler: "co.brushedtype.doppler-macos"
        }
    }
}

nonisolated struct LaunchItem: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var path: String
    /// Follows the item if it is moved or renamed.
    var bookmark: Data?

    init(url: URL) {
        path = url.path(percentEncoded: false)
        bookmark = try? url.bookmarkData()
    }

    var url: URL? {
        if FileManager.default.fileExists(atPath: path) { return URL(filePath: path) }
        guard let bookmark else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: .withoutUI, bookmarkDataIsStale: &stale)
    }
}

nonisolated struct ShortcutItem: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var symbol: String
    var combo: KeyCombo
}

nonisolated struct AppShortcuts: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var shortcuts: [ShortcutItem]
    var id: String { bundleID }
}

nonisolated struct Config: Codable, Equatable, Sendable {
    var appearance = Appearance.system
    var bindingMode = BindingMode.press
    var position = MenuPosition.pointer
    var reduceAnimations = false
    var sound = SoundMode.standard
    var haptics = true
    var showsMenuBarIcon = true
    var bindings: [MenuKind: KeyCombo] = Config.defaultBindings
    var excludedApps: [String] = []
    var launcher: [LaunchItem] = Config.defaultLauncher
    var controller: [AppShortcuts] = Config.defaultController
    var player = PlayerID.appleMusic
    var hasSeenWelcome = false

    /// Control and Option plus the first letter of the menu. macOS and its apps leave this pair almost unused.
    static let defaultBindings: [MenuKind: KeyCombo] = [
        .switcher: KeyCombo(kVK_ANSI_S, [.control, .option], "s"),
        .launcher: KeyCombo(kVK_ANSI_L, [.control, .option], "l"),
        .controller: KeyCombo(kVK_ANSI_C, [.control, .option], "c"),
        .music: KeyCombo(kVK_ANSI_M, [.control, .option], "m"),
    ]

    static var defaultLauncher: [LaunchItem] {
        ["/System/Applications/App Store.app", "/System/Applications/Messages.app",
         "/System/Applications/Calendar.app", "/System/Applications/System Settings.app",
         URL.downloadsDirectory.path(percentEncoded: false)]
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { LaunchItem(url: URL(filePath: $0)) }
    }

    static let defaultController = [
        AppShortcuts(bundleID: "com.apple.finder", name: "Finder", shortcuts: [
            ShortcutItem(name: "Empty Bin", symbol: "xmark.bin", combo: KeyCombo(kVK_Delete, [.shift, .command])),
            ShortcutItem(name: "Go To", symbol: "apple.terminal", combo: KeyCombo(kVK_ANSI_G, [.shift, .command], "g")),
            ShortcutItem(name: "View Options", symbol: "gearshape", combo: KeyCombo(kVK_ANSI_J, .command, "j")),
            ShortcutItem(name: "Downloads", symbol: "arrow.down.circle", combo: KeyCombo(kVK_ANSI_L, [.option, .command], "l")),
        ]),
        AppShortcuts(bundleID: "com.apple.Safari", name: "Safari", shortcuts: [
            ShortcutItem(name: "New Tab", symbol: "plus.square.on.square", combo: KeyCombo(kVK_ANSI_T, .command, "t")),
            ShortcutItem(name: "Tab Overview", symbol: "square.grid.2x2", combo: KeyCombo(kVK_ANSI_Backslash, [.shift, .command], "\\")),
            ShortcutItem(name: "Private", symbol: "hand.raised", combo: KeyCombo(kVK_ANSI_N, [.shift, .command], "n")),
            ShortcutItem(name: "Downloads", symbol: "arrow.down.circle", combo: KeyCombo(kVK_ANSI_L, [.option, .command], "l")),
            ShortcutItem(name: "Sidebar", symbol: "sidebar.left", combo: KeyCombo(kVK_ANSI_L, [.shift, .command], "l")),
        ]),
    ]

    init() {}

    /// The other menu that already opens with `combo`, if any.
    func owner(of combo: KeyCombo, except kind: MenuKind) -> MenuKind? {
        bindings.first { $0.key != kind && $0.value.keyCode == combo.keyCode && $0.value.modifiers == combo.modifiers }?.key
    }

    /// A missing or unreadable setting falls back to its default, so files from other versions still load.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
            (try? values.decodeIfPresent(Value.self, forKey: key)) ?? fallback
        }
        appearance = read(.appearance, appearance)
        bindingMode = read(.bindingMode, bindingMode)
        position = read(.position, position)
        reduceAnimations = read(.reduceAnimations, reduceAnimations)
        sound = read(.sound, sound)
        haptics = read(.haptics, haptics)
        showsMenuBarIcon = read(.showsMenuBarIcon, showsMenuBarIcon)
        bindings = read(.bindings, bindings)
        excludedApps = read(.excludedApps, excludedApps)
        launcher = read(.launcher, launcher)
        controller = read(.controller, controller)
        player = read(.player, player)
        hasSeenWelcome = read(.hasSeenWelcome, hasSeenWelcome)
    }
}
