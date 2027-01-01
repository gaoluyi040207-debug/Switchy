import SwiftUI

struct WelcomeView: View {
    @Bindable var store: Store
    var hotKeys: HotKeyCenter
    var content: MenuContent
    var finish: () -> Void

    @State private var page = 0
    @State private var canControlApps = Permissions.canControlApps

    var body: some View {
        VStack(spacing: 20) {
            Group {
                switch page {
                case 0: intro
                case 1: mode
                case 2: shortcuts
                default: permission
                }
            }
            .frame(maxHeight: .infinity)
            HStack {
                Button("Back") { page -= 1 }.opacity(page == 0 ? 0 : 1).disabled(page == 0)
                Spacer()
                Text("\(page + 1) of 4").foregroundStyle(.secondary)
                Spacer()
                Button(page == 3 ? "Start Using Switchy" : "Continue") {
                    if page == 3 { finish() } else { page += 1 }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 520, height: 600)
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.largeTitle.bold())
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var intro: some View {
        VStack {
            MenuPreview(kind: .switcher, controllerApp: "", store: store, content: content).clipShape(.rect(cornerRadius: 16))
            heading("Welcome to Switchy", "Your apps, files, shortcuts and music in a ring around the pointer.")
        }
    }

    private var mode: some View {
        VStack(spacing: 24) {
            heading("How should menus open?", "You can change this later in Settings.")
            modeButton(.press, "Press Keys", "Press the shortcut, then click a slice.", "hand.tap")
            modeButton(.hold, "Hold Keys", "Hold the shortcut, point at a slice, then let go. Fastest once you know where things are.", "hand.point.up.left.and.text")
        }
    }

    private func modeButton(_ mode: BindingMode, _ title: String, _ text: String, _ symbol: String) -> some View {
        let isOn = store.config.bindingMode == mode
        return Button { store.config.bindingMode = mode } label: {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.largeTitle).frame(width: 50)
                VStack(alignment: .leading) {
                    Text(title).font(.headline)
                    Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isOn ? Color.accentColor : .secondary)
            }
            .padding(16)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(isOn ? Color.accentColor : .clear, lineWidth: 2) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var shortcuts: some View {
        VStack(spacing: 18) {
            heading("Your shortcuts", "Control and Option, plus the first letter. Try one now, or click it to change it.")
            ForEach(MenuKind.allCases) { kind in
                HStack {
                    Label(kind.title, systemImage: kind.symbol).frame(width: 120, alignment: .leading)
                    Spacer()
                    MenuShortcutRecorder(kind: kind, store: store, hotKeys: hotKeys)
                }
            }
        }
    }

    private var permission: some View {
        VStack(spacing: 24) {
            heading("One permission", "The Controller types keyboard shortcuts for you, and macOS asks you to allow that. The other menus work without it.")
            Image(systemName: canControlApps ? "checkmark.shield.fill" : "keyboard.badge.eye")
                .font(.system(size: 80)).foregroundStyle(canControlApps ? .green : .accentColor)
            if canControlApps {
                Text("Allowed").font(.headline)
            } else {
                Button("Allow in System Settings…", action: Permissions.requestControl).controlSize(.large)
            }
            Text("The first time you use Music, macOS also asks whether Switchy may control your player.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .task {
            while !Task.isCancelled {
                canControlApps = Permissions.canControlApps
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
