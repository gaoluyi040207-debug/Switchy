import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct GeneralSettings: View {
    @Bindable var store: Store
    var showWelcome: () -> Void

    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @State private var canControlApps = Permissions.canControlApps

    var body: some View {
        Section("Menus") {
            Picker("Shortcuts", selection: $store.config.bindingMode) {
                Text("Press Keys").tag(BindingMode.press)
                Text("Hold Keys").tag(BindingMode.hold)
            }
            Text(store.config.bindingMode == .press
                 ? "Press the shortcut to open a menu, then click a slice."
                 : "Hold the shortcut, point at a slice, then let go.")
                .font(.callout).foregroundStyle(.secondary)
            Picker("Open at", selection: $store.config.position) {
                Text("Pointer").tag(MenuPosition.pointer)
                Text("Centre of Screen").tag(MenuPosition.center)
            }
        }
        Section("Look and Feel") {
            Picker("Appearance", selection: $store.config.appearance) {
                Text("System").tag(Appearance.system)
                Text("Light").tag(Appearance.light)
                Text("Dark").tag(Appearance.dark)
            }
            Picker("Sounds", selection: $store.config.sound) {
                Text("Off").tag(SoundMode.off)
                Text("Standard").tag(SoundMode.standard)
                Text("Playful").tag(SoundMode.playful)
            }
            Toggle("Haptic feedback", isOn: $store.config.haptics)
            Toggle("Reduce animations", isOn: $store.config.reduceAnimations)
        }
        Section("System") {
            Toggle("Launch at login", isOn: Binding(get: { launchesAtLogin }, set: setLaunchesAtLogin))
            if let loginProblem { Text(loginProblem).font(.callout).foregroundStyle(.orange) }
            Toggle("Show icon in menu bar", isOn: $store.config.showsMenuBarIcon)
            if !store.config.showsMenuBarIcon {
                Text("To open Settings again, open Switchy from the Applications folder.").font(.callout).foregroundStyle(.secondary)
            }
            LabeledContent("Accessibility access") {
                if canControlApps {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("Allow…", action: Permissions.requestControl)
                }
            }
            if !canControlApps {
                Text("The Controller needs this to send shortcuts to apps.").font(.callout).foregroundStyle(.secondary)
            }
            LabeledContent("Introduction") { Button("Show Again", action: showWelcome) }
        }
        .task {
            // macOS sends no notification when the permission changes.
            while !Task.isCancelled {
                canControlApps = Permissions.canControlApps
                launchesAtLogin = SMAppService.mainApp.status == .enabled
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func setLaunchesAtLogin(_ isOn: Bool) {
        loginProblem = nil
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginProblem = error.localizedDescription
        }
        if SMAppService.mainApp.status == .requiresApproval {
            loginProblem = "Allow Switchy in System Settings, under Login Items."
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct SwitcherSettings: View {
    var store: Store
    var hotKeys: HotKeyCenter

    var body: some View {
        MenuShortcutSection(kind: .switcher, store: store, hotKeys: hotKeys)
        Section {
            ForEach(store.config.excludedApps, id: \.self) { bundleID in
                HStack {
                    AppLabel(bundleID: bundleID)
                    Spacer()
                    RemoveButton { store.config.excludedApps.removeAll { $0 == bundleID } }
                }
            }
            AppMenu(title: "Hide App", exclude: store.config.excludedApps) { bundleID, _ in store.config.excludedApps.append(bundleID) }
        } header: {
            Text("Hidden Apps")
        } footer: {
            Text("Hidden apps do not appear in the Switcher.").foregroundStyle(.secondary)
        }
    }
}

struct LauncherSettings: View {
    @Bindable var store: Store
    var hotKeys: HotKeyCenter

    @State private var isDropTarget = false

    var body: some View {
        MenuShortcutSection(kind: .launcher, store: store, hotKeys: hotKeys)
        Section {
            ForEach(Array(store.config.launcher.enumerated()), id: \.element.id) { index, item in
                HStack {
                    Image(nsImage: item.url.map { NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)) } ?? NSImage(systemSymbolName: "questionmark.square.dashed", accessibilityDescription: nil)!)
                        .resizable().scaledToFit().frame(width: 24, height: 24)
                    Text(MenuContent.title(of: item)).lineLimit(1)
                    Spacer()
                    MoveButtons(index: index, count: store.config.launcher.count) { store.config.launcher.swapAt(index, $0) }
                    RemoveButton { store.config.launcher.removeAll { $0.id == item.id } }
                }
                .reorderable(item.id, in: $store.config.launcher)
            }
            Button("Add App, Folder or File…", systemImage: "plus", action: choose)
        } header: {
            Text("Items")
        } footer: {
            Text("You can also drop items here.").foregroundStyle(.secondary)
        }
        .dropDestination(for: URL.self) { urls, _ in add(urls) } isTargeted: { isDropTarget = $0 }
        .listRowBackground(isDropTarget ? Color.accentColor.opacity(0.2) : nil)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = "Add"
        if panel.runModal() == .OK { _ = add(panel.urls) }
    }

    private func add(_ urls: [URL]) -> Bool {
        let known = store.config.launcher.map { URL(filePath: $0.path).standardizedFileURL }
        let new = urls.filter { $0.isFileURL && !known.contains(URL(filePath: $0.path(percentEncoded: false)).standardizedFileURL) }
        store.config.launcher += new.map(LaunchItem.init)
        return !new.isEmpty
    }
}

struct ControllerSettings: View {
    @Bindable var model: SettingsModel
    @Bindable var store: Store
    var hotKeys: HotKeyCenter

    @State private var editing: ShortcutItem?

    private var index: Int? { store.config.controller.firstIndex { $0.bundleID == model.controllerApp } }

    var body: some View {
        MenuShortcutSection(kind: .controller, store: store, hotKeys: hotKeys)
        Section("App") {
            HStack {
                Picker("App", selection: $model.controllerApp) {
                    ForEach(store.config.controller) { app in
                        Label { Text(app.name) } icon: { Image(nsImage: AppLabel.icon(for: app.bundleID, size: 16)) }.tag(app.bundleID)
                    }
                }
                .labelsHidden()
                AppMenu(title: "Add App", exclude: store.config.controller.map(\.bundleID)) { bundleID, name in
                    store.config.controller.append(AppShortcuts(bundleID: bundleID, name: name, shortcuts: []))
                    model.controllerApp = bundleID
                }
                .fixedSize()
                moreMenu
            }
        }
        if let index {
            Section {
                ForEach(Array(store.config.controller[index].shortcuts.enumerated()), id: \.element.id) { position, item in
                    HStack {
                        Button { editing = item } label: {
                            HStack {
                                Image(systemName: item.symbol).frame(width: 24)
                                Text(item.name).lineLimit(1)
                                Spacer()
                                Text(item.combo.display).foregroundStyle(.secondary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help("Edit \(item.name)")
                        MoveButtons(index: position, count: store.config.controller[index].shortcuts.count) {
                            store.config.controller[index].shortcuts.swapAt(position, $0)
                        }
                        RemoveButton { store.config.controller[index].shortcuts.removeAll { $0.id == item.id } }
                    }
                    .reorderable(item.id, in: $store.config.controller[index].shortcuts)
                }
                Button("Add Shortcut…", systemImage: "plus") {
                    editing = ShortcutItem(name: "", symbol: "command", combo: KeyCombo(0, []))
                }
            } header: {
                Text("Shortcuts for \(store.config.controller[index].name)")
            }
            .sheet(item: $editing) { item in
                ShortcutEditor(item: item, isNew: !store.config.controller[index].shortcuts.contains { $0.id == item.id }, save: save)
            }
        } else {
            Text("Add an app to give it shortcuts.").foregroundStyle(.secondary)
        }
    }

    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis.circle") {
            Button("Import Shortcuts…") { ShortcutSharing.chooseImport(into: store) }
            Button("Export Shortcuts for All Apps…") { ShortcutSharing.export(store.config.controller, name: "All Apps") }
                .disabled(store.config.controller.isEmpty)
            if let index {
                let app = store.config.controller[index]
                Button("Export Shortcuts for “\(app.name)”…") { ShortcutSharing.export([app], name: app.name) }
                Divider()
                Button("Remove “\(app.name)”", role: .destructive) {
                    store.config.controller.removeAll { $0.bundleID == app.bundleID }
                    model.controllerApp = store.config.controller.first?.bundleID ?? ""
                }
            }
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func save(_ item: ShortcutItem) {
        guard let index else { return }
        if let position = store.config.controller[index].shortcuts.firstIndex(where: { $0.id == item.id }) {
            store.config.controller[index].shortcuts[position] = item
        } else {
            store.config.controller[index].shortcuts.append(item)
        }
    }
}

struct MusicSettings: View {
    @Bindable var store: Store
    var hotKeys: HotKeyCenter

    var body: some View {
        MenuShortcutSection(kind: .music, store: store, hotKeys: hotKeys)
        Section {
            Picker("Player", selection: $store.config.player) {
                ForEach(PlayerID.allCases, id: \.self) { Text($0.name) }
            }
            .pickerStyle(.radioGroup)
        } header: {
            Text("Player")
        } footer: {
            Text(note).foregroundStyle(.secondary)
        }
        Section {
            LabeledContent("Automation access") { Button("Open System Settings", action: Permissions.openAutomationSettings) }
        } footer: {
            Text("macOS asks once whether Switchy may control your player.").foregroundStyle(.secondary)
        }
    }

    private var note: String {
        switch store.config.player {
        case .appleMusic: "Repeat switches between off, all and one song."
        case .spotify: "Repeat is on or off. Artwork is downloaded from Spotify."
        case .doppler: "Doppler has no repeat control for other apps."
        }
    }
}

// MARK: Shared rows

struct AppLabel: View {
    var bundleID: String

    var body: some View {
        HStack {
            Image(nsImage: Self.icon(for: bundleID, size: 24))
            Text(Self.name(for: bundleID))
        }
    }

    static func icon(for bundleID: String, size: Double) -> NSImage {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let icon = url.map { NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)) } ?? NSWorkspace.shared.icon(for: .applicationBundle)
        icon.size = CGSize(width: size, height: size)
        return icon
    }

    static func name(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return MenuContent.title(of: LaunchItem(url: url))
    }
}

/// Picks a running app, or any other app from disk.
struct AppMenu: View {
    var title: String
    var exclude: [String]
    var add: (_ bundleID: String, _ name: String) -> Void

    var body: some View {
        Menu(title) {
            ForEach(MenuContent.runningApps().filter { !exclude.contains($0.bundleIdentifier ?? "") }, id: \.listID) { app in
                Button { add(app.bundleIdentifier ?? "", app.localizedName ?? "App") } label: {
                    Label { Text(app.localizedName ?? "App") } icon: { Image(nsImage: AppLabel.icon(for: app.bundleIdentifier ?? "", size: 16)) }
                }
            }
            Divider()
            Button("Other…", action: choose)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier,
              !exclude.contains(bundleID) else { return }
        add(bundleID, MenuContent.title(of: LaunchItem(url: url)))
    }
}

struct RemoveButton: View {
    var action: () -> Void
    var body: some View {
        Button("Remove", systemImage: "minus.circle.fill", action: action)
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help("Remove")
    }
}

struct MoveButtons: View {
    var index: Int
    var count: Int
    var swap: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button("Move Up", systemImage: "chevron.up") { swap(index - 1) }.disabled(index == 0).help("Move Up")
            Button("Move Down", systemImage: "chevron.down") { swap(index + 1) }.disabled(index == count - 1).help("Move Down")
        }
        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
    }
}

nonisolated struct DraggedRow: Codable, Transferable {
    var id: UUID
    static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .switchyRow) }
}

extension UTType {
    nonisolated static let switchyRow = UTType(exportedAs: "dev.switchy.row")
}

nonisolated extension Array where Element: Identifiable<UUID> {
    /// Moves the dragged element to where the target is.
    mutating func move(_ id: UUID, onto target: UUID) {
        guard id != target, let from = firstIndex(where: { $0.id == id }), let to = firstIndex(where: { $0.id == target }) else { return }
        insert(remove(at: from), at: to)
    }
}

extension View {
    func reorderable<Item: Identifiable<UUID>>(_ id: UUID, in items: Binding<[Item]>) -> some View {
        contentShape(.rect)
            .draggable(DraggedRow(id: id))
            .dropDestination(for: DraggedRow.self) { rows, _ in
                guard let row = rows.first else { return false }
                withAnimation { items.wrappedValue.move(row.id, onto: id) }
                return true
            }
    }
}
