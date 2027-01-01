import AppKit
import Carbon.HIToolbox
import Observation

/// Global shortcuts. Carbon hot keys need no permission and report both press and release.
@Observable final class HotKeyCenter {
    enum Problem: Equatable {
        case usedBySystem, usedBySwitchy(MenuKind), unavailable

        var message: String {
            switch self {
            case .usedBySystem: "macOS already uses this shortcut."
            case .usedBySwitchy(let kind): "\(kind.title) already uses this shortcut."
            case .unavailable: "Another app already uses this shortcut."
            }
        }
    }

    @ObservationIgnored var onPress: (MenuKind) -> Void = { _ in }
    @ObservationIgnored var onRelease: (MenuKind) -> Void = { _ in }
    private(set) var problems: [MenuKind: Problem] = [:]

    @ObservationIgnored private var registered: [MenuKind: EventHotKeyRef] = [:]
    @ObservationIgnored private var bindings: [MenuKind: KeyCombo] = [:]
    @ObservationIgnored private var handler: EventHandlerRef?
    private static let signature: OSType = 0x5357_4348   // "SWCH"

    /// True while a shortcut is being recorded, so the old ones do not fire.
    var isPaused = false { didSet { if isPaused != oldValue { register() } } }

    func start(_ bindings: [MenuKind: KeyCombo]) {
        installHandler()
        self.bindings = bindings
        register()
    }

    private func register() {
        registered.values.forEach { UnregisterEventHotKey($0) }
        registered = [:]
        guard !isPaused else { return }
        problems = [:]
        var taken: [KeyCombo: MenuKind] = [:]
        for (number, kind) in MenuKind.allCases.enumerated() {
            guard var combo = bindings[kind] else { continue }
            combo.character = nil
            if let owner = taken[combo] {
                problems[kind] = .usedBySwitchy(owner)
                continue
            }
            taken[combo] = kind
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(combo.keyCode), combo.modifiers.carbon,
                                             EventHotKeyID(signature: Self.signature, id: UInt32(number)),
                                             GetEventDispatcherTarget(), 0, &reference)
            if status == noErr, let reference {
                registered[kind] = reference
                if Self.isUsedBySystem(combo) { problems[kind] = .usedBySystem }
            } else {
                log.error("Could not register \(kind.rawValue) shortcut: \(status)")
                problems[kind] = .unavailable
            }
        }
    }

    static func isUsedBySystem(_ combo: KeyCombo) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let entries = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return entries.contains {
            ($0[kHISymbolicHotKeyEnabled] as? Bool) == true
                && ($0[kHISymbolicHotKeyCode] as? Int) == Int(combo.keyCode)
                && ($0[kHISymbolicHotKeyModifiers] as? Int).map { UInt32($0) & 0x1F00 } == combo.modifiers.carbon
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        let events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let isPress = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let number = Int(id.id)
            guard MenuKind.allCases.indices.contains(number) else { return OSStatus(eventNotHandledErr) }
            let address = UInt(bitPattern: context)
            // Carbon delivers these on the main thread.
            MainActor.assumeIsolated {
                let center = Unmanaged<HotKeyCenter>.fromOpaque(UnsafeRawPointer(bitPattern: address)!).takeUnretainedValue()
                let kind = MenuKind.allCases[number]
                if isPress { center.onPress(kind) } else { center.onRelease(kind) }
            }
            return noErr
        }, events.count, events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
