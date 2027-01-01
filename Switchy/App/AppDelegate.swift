import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var app: AppServices?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests run inside the app and create the parts they need themselves.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        let app = AppServices(store: Store())
        self.app = app
        app.start()
    }

    func applicationWillTerminate(_ notification: Notification) { app?.store.save() }

    /// Opening Switchy again shows Settings, which rescues people who hid the menu bar icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        app?.showSettings()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let app else { return }
        app.showSettings(tab: .controller)
        for url in urls where url.isFileURL { ShortcutSharing.importFile(url, into: app.store) }
    }
}

/// Creates the parts of the app and connects them.
final class AppServices {
    let store: Store
    let hotKeys = HotKeyCenter()
    let music = MusicController()
    let content: MenuContent
    let feedback: Feedback
    let pie: PieMenuController

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private lazy var settings = SettingsModel()

    init(store: Store) {
        self.store = store
        content = MenuContent(store: store, music: music)
        feedback = Feedback(store: store)
        pie = PieMenuController(store: store, music: music, content: content, feedback: feedback)
    }

    func start() {
        NSApp.mainMenu = MainMenu.make(target: self)
        pie.onOpenSettings = { [weak self] in
            guard let self else { return }
            showSettings(tab: SettingsTab(menu: pie.kind))
        }
        hotKeys.onPress = { [weak self] in self?.pie.shortcutPressed($0) }
        hotKeys.onRelease = { [weak self] in self?.pie.shortcutReleased($0) }
        hotKeys.start(store.config.bindings)
        store.onChange = { [weak self] in self?.settingsChanged(from: $0, to: $1) }
        applyAppearance()
        updateStatusItem()
        pie.prepare()
        if !store.config.hasSeenWelcome { showWelcome() }
    }

    private func settingsChanged(from old: Config, to new: Config) {
        if old.bindings != new.bindings { hotKeys.start(new.bindings) }
        if old.appearance != new.appearance { applyAppearance() }
        if old.showsMenuBarIcon != new.showsMenuBarIcon { updateStatusItem() }
        if old.reduceAnimations != new.reduceAnimations { pie.refreshView() }
    }

    private func applyAppearance() {
        NSApp.appearance = switch store.config.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    // MARK: Menu bar

    private func updateStatusItem() {
        guard store.config.showsMenuBarIcon else {
            statusItem.map(NSStatusBar.system.removeStatusItem)
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "chart.pie.fill", accessibilityDescription: "Switchy")
        let menu = NSMenu()
        for kind in MenuKind.allCases {
            let entry = menu.addItem(withTitle: "Open \(kind.title)", action: #selector(openFromMenu), keyEquivalent: "")
            entry.target = self
            entry.representedObject = kind.rawValue
            entry.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit Switchy", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func openFromMenu(_ sender: NSMenuItem) {
        guard let kind = (sender.representedObject as? String).flatMap(MenuKind.init) else { return }
        pie.open(kind, mode: .press)
    }

    // MARK: Windows

    @objc func openSettings() { showSettings() }

    func showSettings(tab: SettingsTab? = nil) {
        if let tab { settings.tab = tab }
        if settingsWindow == nil {
            let view = SettingsView(model: settings, store: store, hotKeys: hotKeys, content: content) { [weak self] in self?.showWelcome() }
            settingsWindow = makeWindow(title: "Switchy Settings", view: view)
        }
        present(settingsWindow)
    }

    func showWelcome() {
        if welcomeWindow == nil {
            let view = WelcomeView(store: store, hotKeys: hotKeys, content: content) { [weak self] in
                self?.store.config.hasSeenWelcome = true
                self?.welcomeWindow?.close()
                self?.welcomeWindow = nil
            }
            welcomeWindow = makeWindow(title: "Welcome to Switchy", view: view)
        }
        present(welcomeWindow)
    }

    private func makeWindow(title: String, view: some View) -> NSWindow {
        let controller = NSHostingController(rootView: view)
        controller.safeAreaRegions = []   // the content reaches under the title bar
        let window = NSWindow(contentViewController: controller)
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.setContentSize(controller.view.fittingSize)
        window.center()
        return window
    }

    private func present(_ window: NSWindow?) {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

/// Not visible for a menu bar app, but it makes ⌘C, ⌘V, ⌘W and ⌘Q work.
enum MainMenu {
    static func make(target: AppServices) -> NSMenu {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "Settings…", action: #selector(AppServices.openSettings), keyEquivalent: ",").target = target
        app.addItem(withTitle: "Quit Switchy", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        window.addItem(withTitle: "Minimise", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m")
        for menu in [app, edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }
}
