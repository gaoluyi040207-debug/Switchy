import SwiftUI

struct ShortcutEditor: View {
    @State var item: ShortcutItem
    var isNew: Bool
    var save: (ShortcutItem) -> Void

    @State private var combo: KeyCombo?
    @State private var showsSymbols = false
    @Environment(\.dismiss) private var dismiss

    init(item: ShortcutItem, isNew: Bool, save: @escaping (ShortcutItem) -> Void) {
        _item = State(initialValue: item)
        _combo = State(initialValue: isNew ? nil : item.combo)
        self.isNew = isNew
        self.save = save
    }

    private var name: String { item.name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "New Shortcut" : "Edit Shortcut").font(.headline)
            HStack {
                Button { showsSymbols = true } label: {
                    Image(systemName: item.symbol).font(.title2).frame(width: 34, height: 30)
                }
                .accessibilityLabel("Icon")
                .accessibilityValue(item.symbol)
                .popover(isPresented: $showsSymbols) { SymbolPicker(selection: $item.symbol) }
                TextField("Name", text: $item.name)
            }
            ShortcutRecorder(combo: $combo, isGlobal: false)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") {
                    guard let combo else { return }
                    item.name = name
                    item.combo = combo
                    save(item)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.isEmpty || combo == nil)
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}

/// Every SF Symbol on this Mac, searchable by name and by Apple's own keywords.
enum SymbolLibrary {
    static let all: [String] = {
        let names = read("symbol_order") as? [String] ?? ["command", "star", "gearshape", "doc", "folder", "trash", "plus", "magnifyingglass"]
        // Skip variants for other writing systems.
        let scripts: Set = ["ar", "he", "hi", "ja", "ko", "th", "zh", "my", "km", "bn", "gu", "kn", "ml", "mr", "or", "pa", "sat", "si", "ta", "te", "mni", "rtl", "el", "ru"]
        let usable = names.filter { !scripts.contains(String($0.split(separator: ".").last ?? "")) }
        // Hundreds of numbered symbols come first in Apple's order. Show them last.
        return usable.filter { $0.first?.isNumber != true } + usable.filter { $0.first?.isNumber == true }
    }()

    private static let keywords = read("symbol_search") as? [String: [String]] ?? [:]

    private static func read(_ name: String) -> Any? {
        let url = URL(filePath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/\(name).plist")
        return (try? Data(contentsOf: url)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) }
    }

    static func search(_ text: String) -> [String] {
        let words = text.lowercased().split(separator: " ")
        guard !words.isEmpty else { return all }
        return all.filter { name in
            words.allSatisfy { word in name.contains(word) || keywords[name]?.contains { $0.contains(word) } == true }
        }
    }
}

struct SymbolPicker: View {
    @Binding var selection: String
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let symbols = SymbolLibrary.search(search)
        VStack(spacing: 0) {
            TextField("Search Icons", text: $search).textFieldStyle(.roundedBorder).padding(12)
            Divider()
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 6), count: 7), spacing: 6) {
                    ForEach(symbols, id: \.self) { symbol in
                        Button {
                            selection = symbol
                            dismiss()
                        } label: {
                            Image(systemName: symbol).font(.system(size: 17)).frame(width: 36, height: 36)
                                .background(symbol == selection ? Color.accentColor.opacity(0.3) : .clear, in: .rect(cornerRadius: 8))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help(symbol)
                        .accessibilityLabel(symbol)
                    }
                }
                .padding(12)
            }
            .overlay { if symbols.isEmpty { ContentUnavailableView.search(text: search) } }
        }
        .frame(width: 320, height: 340)
    }
}
