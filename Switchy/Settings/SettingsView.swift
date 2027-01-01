import SwiftUI

enum SettingsTab: String, CaseIterable {
    case general, switcher, launcher, controller, music

    init(menu: MenuKind) { self = SettingsTab(rawValue: menu.rawValue) ?? .general }
    var menu: MenuKind { MenuKind(rawValue: rawValue) ?? .switcher }
    var title: String { self == .general ? "General" : menu.title }
}

@Observable final class SettingsModel {
    var tab = SettingsTab.general
    /// The app whose shortcuts are being edited.
    var controllerApp = "com.apple.finder"
}

struct SettingsView: View {
    @Bindable var model: SettingsModel
    var store: Store
    var hotKeys: HotKeyCenter
    var content: MenuContent
    var showWelcome: () -> Void

    static let size = CGSize(width: 840, height: 620)

    var body: some View {
        HStack(spacing: 0) {
            MenuPreview(kind: model.tab.menu, controllerApp: model.controllerApp, store: store, content: content)
                .frame(width: 390)
            Divider()
            VStack(spacing: 0) {
                Picker("Section", selection: $model.tab) {
                    ForEach(SettingsTab.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.top, 14)
                .padding(.horizontal, 20)
                Form {
                    switch model.tab {
                    case .general: GeneralSettings(store: store, showWelcome: showWelcome)
                    case .switcher: SwitcherSettings(store: store, hotKeys: hotKeys)
                    case .launcher: LauncherSettings(store: store, hotKeys: hotKeys)
                    case .controller: ControllerSettings(model: model, store: store, hotKeys: hotKeys)
                    case .music: MusicSettings(store: store, hotKeys: hotKeys)
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// A working ring next to the settings. It shows every change at once.
struct MenuPreview: View {
    var kind: MenuKind
    var controllerApp: String
    var store: Store
    var content: MenuContent

    @State private var pie = PieModel()
    @State private var music = MusicController()

    private struct Input: Equatable {
        var kind: MenuKind
        var app: String
        var config: Config
    }

    var body: some View {
        let input = Input(kind: kind, app: controllerApp, config: store.config)
        ZStack {
            DottedBackground()
            VStack(spacing: 6) {
                PieView(model: pie, music: music, blursDesktop: false, forcesReducedMotion: store.config.reduceAnimations)
                    .onContinuousHover { phase in
                        guard case .active(let point) = phase else { return select(nil) }
                        let half = pie.layout.outer * (1 + PieView.marginRatio)
                        select(CGVector(dx: point.x - half, dy: point.y - half))
                    }
                Text(kind.title).font(.title2.bold())
                Text(kind.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
        }
        .clipped()
        .onAppear { update(input) }
        .onDisappear { music.stop() }
        .onChange(of: input) { _, new in update(new) }
    }

    private func select(_ offset: CGVector?) {
        let index = offset.flatMap { pie.layout.slice(at: $0, current: pie.selectedItem, limit: pie.layout.outer) }
        pie.target = index.map(MenuSession.Target.item)
        let tilt = offset.map { CGVector(dx: max(-1, min(1, $0.dx / pie.layout.outer)), dy: max(-1, min(1, $0.dy / pie.layout.outer))) }
        pie.tilt = tilt ?? .zero
    }

    private func update(_ input: Input) {
        let menu = if kind == .controller, let app = input.config.controller.first(where: { $0.bundleID == input.app }) {
            content.controllerPreview(for: app)
        } else {
            content.menu(for: kind)
        }
        pie.kind = kind
        pie.target = nil
        pie.items = menu.items
        pie.layout = kind == .music ? .music(outer: 128) : .even(menu.items.count, outer: 128)
        pie.centerIcon = menu.centerIcon
        pie.message = menu.message
        if kind == .music { music.start(input.config.player) } else { music.stop() }
    }
}

struct DottedBackground: View {
    var body: some View {
        Canvas { context, size in
            for x in stride(from: 9.0, to: size.width, by: 18) {
                for y in stride(from: 9.0, to: size.height, by: 18) {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)), with: .color(.primary.opacity(0.12)))
                }
            }
        }
        .background(.background.secondary)
        .accessibilityHidden(true)
    }
}
