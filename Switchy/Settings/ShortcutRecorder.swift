import AppKit
import SwiftUI

/// Records a key combination, drawn as a row of keycaps.
struct ShortcutRecorder: View {
    @Binding var combo: KeyCombo?
    /// Global shortcuts need a modifier; the ones sent to apps do not.
    var isGlobal: Bool
    var onRecordingChange: (Bool) -> Void = { _ in }

    @State private var recorder = Recorder()

    var body: some View {
        let isRecording = recorder.isRecording
        let modifiers = isRecording ? recorder.modifiers : combo?.modifiers ?? []
        HStack(spacing: 5) {
            Button(action: toggle) {
                HStack(spacing: 5) {
                    Keycap(symbol: "⇧", name: "shift", isOn: modifiers.contains(.shift))
                    Keycap(symbol: "⌃", name: "control", isOn: modifiers.contains(.control))
                    Keycap(symbol: "⌥", name: "option", isOn: modifiers.contains(.option))
                    Keycap(symbol: "⌘", name: "command", isOn: modifiers.contains(.command))
                    Keycap(symbol: isRecording ? "…" : combo?.keyName ?? "–", name: "key", isOn: !isRecording && combo != nil)
                }
                .padding(4)
                .overlay { RoundedRectangle(cornerRadius: 11).stroke(isRecording ? Color.accentColor : .clear, lineWidth: 2) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shortcut")
            .accessibilityValue(isRecording ? "Recording" : combo?.display ?? "None")
            .accessibilityHint("Press, then type the new shortcut")
            Button("Remove Shortcut", systemImage: "xmark.circle.fill") { combo = nil }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .opacity(combo == nil || isRecording ? 0 : 1)
                .disabled(combo == nil || isRecording)
        }
        .help(isRecording ? "Type a shortcut, or press Esc to cancel" : "Click to record a new shortcut")
        .onDisappear { recorder.stop() }
        .onChange(of: isRecording) { _, new in onRecordingChange(new) }
    }

    private func toggle() {
        if recorder.isRecording { return recorder.stop() }
        recorder.start(isGlobal: isGlobal) { combo = $0 }
    }
}

@Observable private final class Recorder {
    private(set) var isRecording = false
    private(set) var modifiers: Modifiers = []
    @ObservationIgnored private var monitor: Any?

    func start(isGlobal: Bool, onRecord: @escaping (KeyCombo) -> Void) {
        stop()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            switch event.type {
            case .flagsChanged:
                modifiers = Modifiers(event.modifierFlags)
                return event
            case .leftMouseDown:
                // Let the click through first, so a click on the recorder itself reads as "stop".
                DispatchQueue.main.async { if self.monitor != nil { self.stop() } }
                return event
            default:
                let combo = KeyCombo(event: event)
                if event.keyCode == 53, combo.modifiers.isEmpty {
                    stop()
                } else if isGlobal, !combo.isUsableAsGlobalShortcut {
                    NSSound.beep()
                } else {
                    stop()
                    onRecord(combo)
                }
                return nil
            }
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        isRecording = false
        modifiers = []
    }
}

struct Keycap: View {
    var symbol: String
    var name: String
    var isOn: Bool

    var body: some View {
        VStack(spacing: 1) {
            Text(symbol).font(.system(size: symbol.count > 2 ? 12 : 16, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
            Text(name).font(.system(size: 8))
        }
        .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        .frame(width: 48, height: 42)
        .background(isOn ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.quaternary), in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12)) }
        .shadow(color: .black.opacity(0.2), radius: 0.5, y: 1)
    }
}

/// Records the shortcut that opens a menu. A shortcut that another menu uses is refused.
struct MenuShortcutRecorder: View {
    var kind: MenuKind
    var store: Store
    var hotKeys: HotKeyCenter

    @State private var refusedOwner: MenuKind?

    var body: some View {
        let problem = refusedOwner.map(HotKeyCenter.Problem.usedBySwitchy) ?? hotKeys.problems[kind]
        VStack(alignment: .leading, spacing: 6) {
            ShortcutRecorder(combo: Binding(get: { store.config.bindings[kind] }, set: record), isGlobal: true) { isRecording in
                hotKeys.isPaused = isRecording
                if isRecording { refusedOwner = nil }
            }
            if let problem {
                Label(problem.message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }
        }
    }

    private func record(_ combo: KeyCombo?) {
        refusedOwner = combo.flatMap { store.config.owner(of: $0, except: kind) }
        if refusedOwner == nil { store.config.bindings[kind] = combo } else { NSSound.beep() }
    }
}

struct MenuShortcutSection: View {
    var kind: MenuKind
    var store: Store
    var hotKeys: HotKeyCenter

    var body: some View {
        Section("Shortcut") {
            MenuShortcutRecorder(kind: kind, store: store, hotKeys: hotKeys)
                .id(kind)   // a warning belongs to one menu only
                .frame(maxWidth: .infinity)
        }
    }
}
