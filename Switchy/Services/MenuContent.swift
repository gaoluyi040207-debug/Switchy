import AppKit

/// Builds the items for each menu.
final class MenuContent {
    struct Menu {
        var items: [PieItem] = []
        var origin: Int?
        var centerIcon: NSImage?
        var message: String?
    }

    private let store: Store
    private let music: MusicController
    private let icons = IconCache()

    init(store: Store, music: MusicController) {
        self.store = store
        self.music = music
    }

    func menu(for kind: MenuKind) -> Menu {
        switch kind {
        case .switcher: switcher()
        case .launcher: launcher()
        case .controller: controller(for: NSWorkspace.shared.frontmostApplication)
        case .music: Menu(items: MusicCommand.allCases.map { command in
            PieItem(id: command.rawValue, title: command.title, icon: .symbol(command.symbol)) { [music] in music.perform(command) }
        })
        }
    }

    /// Apps with a Dock icon, in launch order, so each keeps its place in the ring.
    static func runningApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && !$0.isTerminated
        }
    }

    private func switcher() -> Menu {
        let apps = Self.runningApps().filter { !store.config.excludedApps.contains($0.bundleIdentifier ?? "") }
        let items = apps.map { app in
            PieItem(id: app.listID, title: app.localizedName ?? "App",
                    icon: .image(icons.icon(forFile: app.bundleURL?.path(percentEncoded: false), fallback: app.icon))) {
                AppActions.switchTo(app)
            }
        }
        return Menu(items: items, origin: apps.firstIndex { $0.isActive },
                    message: items.isEmpty ? "No apps to switch to" : nil)
    }

    private func launcher() -> Menu {
        let items = store.config.launcher.map { item in
            let url = item.url
            return PieItem(id: item.id.uuidString, title: Self.title(of: item),
                           icon: url.map { .image(icons.icon(forFile: $0.path(percentEncoded: false))) } ?? .symbol("questionmark.square.dashed")) {
                if let url { AppActions.open(url) } else { NSSound.beep() }
            }
        }
        return Menu(items: items, message: items.isEmpty ? "Add apps, folders and files in Settings.\nPress , to open it." : nil)
    }

    static func title(of item: LaunchItem) -> String {
        guard let url = item.url else {
            return URL(filePath: item.path).deletingPathExtension().lastPathComponent + " (missing)"
        }
        let name = FileManager.default.displayName(atPath: url.path(percentEncoded: false))
        return url.pathExtension == "app" && name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    func controller(for app: NSRunningApplication?) -> Menu {
        guard let app, let bundleID = app.bundleIdentifier else { return Menu(message: "No app is active") }
        let name = app.localizedName ?? "this app"
        let shortcuts = store.config.controller.first { $0.bundleID == bundleID }?.shortcuts ?? []
        let items = shortcuts.map { shortcut in
            PieItem(id: shortcut.id.uuidString, title: shortcut.name, detail: shortcut.combo.display, icon: .symbol(shortcut.symbol)) {
                AppActions.press(shortcut.combo, in: app)
            }
        }
        return Menu(items: items,
                    centerIcon: icons.icon(forFile: app.bundleURL?.path(percentEncoded: false), fallback: app.icon),
                    message: items.isEmpty ? "No shortcuts for \(name) yet.\nPress , to add some." : nil)
    }

    /// The Settings preview shows the chosen app whether or not it is running.
    func controllerPreview(for app: AppShortcuts) -> Menu {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)
        return Menu(items: app.shortcuts.map {
            PieItem(id: $0.id.uuidString, title: $0.name, detail: $0.combo.display, icon: .symbol($0.symbol)) {}
        }, centerIcon: url.map { icons.icon(forFile: $0.path(percentEncoded: false)) } ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil))
    }
}

extension NSRunningApplication {
    /// The process identifier alone is not unique: macOS reports -1 for some hidden apps.
    var listID: String { "\(processIdentifier) \(bundleURL?.path(percentEncoded: false) ?? localizedName ?? "")" }
}
