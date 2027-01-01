import AppKit
import Carbon.HIToolbox

nonisolated struct Modifiers: OptionSet, Codable, Hashable, Sendable {
    let rawValue: UInt8
    static let shift = Modifiers(rawValue: 1)
    static let control = Modifiers(rawValue: 2)
    static let option = Modifiers(rawValue: 4)
    static let command = Modifiers(rawValue: 8)

    init(rawValue: UInt8) { self.rawValue = rawValue }

    init(_ flags: NSEvent.ModifierFlags) {
        var result: Modifiers = []
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.command) { result.insert(.command) }
        self = result
    }

    var carbon: UInt32 {
        var result = 0
        if contains(.shift) { result |= shiftKey }
        if contains(.control) { result |= controlKey }
        if contains(.option) { result |= optionKey }
        if contains(.command) { result |= cmdKey }
        return UInt32(result)
    }

    var eventFlags: CGEventFlags {
        var result: CGEventFlags = []
        if contains(.shift) { result.insert(.maskShift) }
        if contains(.control) { result.insert(.maskControl) }
        if contains(.option) { result.insert(.maskAlternate) }
        if contains(.command) { result.insert(.maskCommand) }
        return result
    }

    /// Standard macOS order: ⌃⌥⇧⌘
    var symbols: String {
        (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "")
            + (contains(.shift) ? "⇧" : "") + (contains(.command) ? "⌘" : "")
    }
}

/// A key plus modifiers. `character` is what the key typed when it was recorded, so the
/// combination still means the same thing on another keyboard layout.
nonisolated struct KeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt16
    var modifiers: Modifiers
    var character: String?

    init(_ keyCode: Int, _ modifiers: Modifiers, _ character: String? = nil) {
        self.keyCode = UInt16(keyCode)
        self.modifiers = modifiers
        self.character = character
    }
}

extension KeyCombo {
    init(event: NSEvent) {
        let code = Int(event.keyCode)
        let named = KeyboardLayout.specialKeys[code] != nil
        self.init(code, Modifiers(event.modifierFlags), named ? nil : KeyboardLayout.character(for: event.keyCode))
    }

    var keyName: String {
        KeyboardLayout.specialKeys[Int(keyCode)] ?? (character ?? KeyboardLayout.character(for: keyCode))?.uppercased() ?? "?"
    }

    var display: String { modifiers.symbols + keyName }

    /// Function keys are the only ones that are safe as a global shortcut on their own.
    var isUsableAsGlobalShortcut: Bool {
        !modifiers.subtracting(.shift).isEmpty || KeyboardLayout.functionKeys.contains(Int(keyCode))
    }

    /// The physical key that types `character` on the current layout.
    var resolvedKeyCode: UInt16 {
        guard let character else { return keyCode }
        if KeyboardLayout.character(for: keyCode) == character { return keyCode }
        return KeyboardLayout.keyCode(for: character) ?? keyCode
    }
}

enum KeyboardLayout {
    static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    static let specialKeys: [Int: String] = {
        var keys = [
            kVK_Tab: "Tab", kVK_Space: "Space", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤",
            kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "Esc", kVK_Home: "↖", kVK_End: "↘",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Help: "Help",
        ]
        for (index, code) in functionKeys.enumerated() { keys[code] = "F\(index + 1)" }
        return keys
    }()

    static func character(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes -> String? in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var deadKeys: UInt32 = 0
            var characters = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, 4, &length, &characters)
            guard status == noErr, length > 0 else { return nil }
            let text = String(utf16CodeUnits: characters, count: length)
            return text.trimmingCharacters(in: .controlCharacters.union(.whitespaces)).isEmpty ? nil : text
        }
    }

    static func keyCode(for character: String) -> UInt16? {
        (0..<128).first { self.character(for: $0) == character }
    }
}
