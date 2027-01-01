import AppKit
import SwiftUI

final class PiePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Opens, tracks and closes the live pie menu.
final class PieMenuController: NSObject {
    static let outerRadius = 150.0
    static let gearDelay = 5.0

    let model = PieModel()
    var onOpenSettings: () -> Void = {}

    private let store: Store
    private let music: MusicController
    private let content: MenuContent
    private let feedback: Feedback
    private let panel: PiePanel
    private var hostingView: NSHostingView<AnyView>

    private(set) var session: MenuSession?
    private(set) var kind = MenuKind.switcher
    private var heldModifiers: Modifiers = []
    private var openedAt = Date.distantPast
    private var displayLink: CADisplayLink?
    private var monitors: [Any] = []
    private var closing: Task<Void, Never>?

    var isOpen: Bool { session != nil }
    var window: NSWindow { panel }

    init(store: Store, music: MusicController, content: MenuContent, feedback: Feedback) {
        self.store = store
        self.music = music
        self.content = content
        self.feedback = feedback
        let side = Self.outerRadius * 2 * (1 + PieView.marginRatio)
        panel = PiePanel(contentRect: CGRect(x: 0, y: 0, width: side, height: side),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hostingView = NSHostingView(rootView: AnyView(EmptyView()))
        super.init()

        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.title = "Switchy"
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        refreshView()

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(self, selector: #selector(interrupted), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: NSWindow.didResignKeyNotification, object: panel)
    }

    func refreshView() {
        hostingView.rootView = AnyView(
            PieView(model: model, music: music, blursDesktop: true, forcesReducedMotion: store.config.reduceAnimations) { [weak self] target in
                self?.activate(target)
            })
        model.isExpanded = false
    }

    /// Loads icons and draws the ring once, invisibly, so the first real opening is as fast as the rest.
    func prepare() {
        guard session == nil else { return }
        _ = content.menu(for: .launcher)
        model.items = content.menu(for: .switcher).items
        model.layout = .even(model.items.count, outer: Self.outerRadius)
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        hidePanel()
        panel.ignoresMouseEvents = false
    }

    // MARK: Shortcut events

    func shortcutPressed(_ kind: MenuKind) {
        guard session != nil else { return open(kind) }
        if self.kind != kind {
            close(animated: false)
            open(kind)
        } else if session?.mode == .hold {
            step(1)
        } else {
            close()
        }
    }

    /// Only needed for shortcuts without modifiers, such as F13. Others are watched while open.
    func shortcutReleased(_ kind: MenuKind) {
        if self.kind == kind, session?.mode == .hold, heldModifiers.isEmpty { keysReleased() }
    }

    // MARK: Opening and closing

    /// `mode` is overridden when the menu is opened with the mouse, where there is no key to hold.
    func open(_ kind: MenuKind, mode: BindingMode? = nil) {
        closing?.cancel()
        self.kind = kind
        let menu = content.menu(for: kind)
        let layout = kind == .music ? .music(outer: Self.outerRadius) : PieLayout.even(menu.items.count, outer: Self.outerRadius)

        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let area = (store.config.position == .center ? NSScreen.main ?? screen : screen).visibleFrame
        let wanted = store.config.position == .center ? CGPoint(x: area.midX, y: area.midY) : pointer
        let center = PieLayout.clamp(center: wanted, size: Self.outerRadius * 2 + 12, in: area)
        panel.setFrameOrigin(CGPoint(x: (center.x - panel.frame.width / 2).rounded(), y: (center.y - panel.frame.height / 2).rounded()))

        session = MenuSession(layout: layout, mode: mode ?? store.config.bindingMode, origin: menu.origin, pointer: pointerOffset)
        heldModifiers = store.config.bindings[kind]?.modifiers ?? []
        openedAt = .now

        model.kind = kind
        model.layout = layout
        model.items = menu.items
        model.centerIcon = menu.centerIcon
        model.message = menu.message
        model.target = nil
        model.showsGear = false
        model.tilt = .zero
        if kind == .music { music.start(store.config.player) }

        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        model.isExpanded = true
        startTracking()
        feedback.opened()
        announce(menu.message ?? "\(kind.title), \(menu.items.count) items")
    }

    func close(animated: Bool = true) {
        guard session != nil else { return }
        session = nil
        displayLink?.invalidate()
        displayLink = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        music.stop()
        guard animated else { return hidePanel() }
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.1
            panel.animator().alphaValue = 0
        }
        closing = Task {
            try? await Task.sleep(for: .milliseconds(110))
            if !Task.isCancelled { hidePanel() }
        }
    }

    private func hidePanel() {
        panel.orderOut(nil)
        model.isExpanded = false
        model.target = nil
        model.items = []
    }

    @objc private func interrupted(_ notification: Notification) {
        close()
    }

    // MARK: Tracking

    private var pointerOffset: CGVector {
        let pointer = NSEvent.mouseLocation
        return CGVector(dx: pointer.x - panel.frame.midX, dy: panel.frame.midY - pointer.y)
    }

    private func startTracking() {
        displayLink = hostingView.displayLink(target: self, selector: #selector(tick))
        displayLink?.add(to: .main, forMode: .common)
        let inside = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]) { [weak self] event in
            guard let self, self.session != nil else { return event }
            return self.handle(event) ? nil : event
        }
        let outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
        monitors = [inside, outside].compactMap(\.self)
    }

    /// Runs once per screen refresh while the menu is open, and never otherwise.
    @objc private func tick() {
        guard let session else { return }
        if !session.showsGear, Date.now.timeIntervalSince(openedAt) >= Self.gearDelay {
            self.session?.showsGear = true
            withAnimation(.spring(response: 0.3)) { model.showsGear = true }
        }
        pointerMoved(to: pointerOffset)
        if session.mode == .hold, !heldModifiers.isEmpty, Self.pressedModifiers.isDisjoint(with: heldModifiers) {
            keysReleased()
        }
    }

    /// The session state can lag behind the keyboard by a few frames, so a key counts as held if either says so.
    private static var pressedModifiers: Modifiers {
        let hardware = NSEvent.ModifierFlags(rawValue: UInt(CGEventSource.flagsState(.hidSystemState).rawValue))
        return Modifiers(NSEvent.modifierFlags.union(hardware))
    }

    func pointerMoved(to offset: CGVector) {
        session?.pointerMoved(to: offset)
        if kind == .controller {
            let reach = Self.outerRadius
            let tilt = CGVector(dx: max(-1, min(1, offset.dx / reach)), dy: max(-1, min(1, offset.dy / reach)))
            if tilt != model.tilt { model.tilt = tilt }
        }
        showSelection()
    }

    private func step(_ amount: Int) {
        session?.step(amount)
        showSelection()
    }

    private func showSelection() {
        guard let target = session?.target else {
            if model.target != nil { model.target = nil }
            return
        }
        guard target != model.target else { return }
        model.target = target
        switch target {
        case .item(let index):
            feedback.selected(index)
            if model.items.indices.contains(index) { announce(model.items[index].title) }
        case .settings:
            feedback.selected(0)
            announce("Settings")
        }
    }

    // MARK: Input

    private func handle(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else {
            // Clicks in Switchy's own windows close the menu; clicks on the panel choose.
            guard event.window === panel else { close(); return false }
            if event.type == .leftMouseUp || event.type == .rightMouseUp {
                pointerMoved(to: pointerOffset)
                perform(session?.confirm() ?? .none)
            }
            return true
        }
        // From the Latin layout, because a Chinese or Japanese keyboard types “，” with the comma key.
        return handleKey(code: Int(event.keyCode), characters: KeyboardLayout.character(for: event.keyCode), shift: event.modifierFlags.contains(.shift))
    }

    func handleKey(code: Int, characters: String?, shift: Bool) -> Bool {
        switch code {
        case 53: close()                                   // Esc
        case 48:                                           // Tab, or ⇧Tab for backwards
            // Shift that is held as part of the menu's own shortcut does not count.
            step(shift && !(session?.mode == .hold && heldModifiers.contains(.shift)) ? -1 : 1)
        case 36, 76, 49: perform(session?.confirm() ?? .none)   // Return, Enter, Space
        case 126: move(.up)
        case 124: move(.right)
        case 125: move(.down)
        case 123: move(.left)
        default:
            if characters == "," { perform(.openSettings) }
        }
        return true
    }

    private func move(_ direction: PieDirection) {
        session?.move(direction)
        showSelection()
    }

    func keysReleased() {
        guard let outcome = session?.released() else { return }
        perform(outcome, isRelease: true)
    }

    /// Chosen with VoiceOver or another assistive device.
    private func activate(_ target: MenuSession.Target) {
        switch target {
        case .item(let index): perform(.commit(index))
        case .settings: perform(.openSettings)
        }
    }

    private func perform(_ outcome: MenuSession.Outcome, isRelease: Bool = false) {
        switch outcome {
        case .none: break
        case .dismiss: close()
        case .openSettings:
            close()
            onOpenSettings()
        case .commit(let index):
            guard model.items.indices.contains(index) else { return close() }
            let item = model.items[index]
            feedback.committed()
            // The music remote stays open so several controls can be used in a row.
            if kind != .music || isRelease { close(animated: false) }
            item.run()
        }
    }

    private func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
