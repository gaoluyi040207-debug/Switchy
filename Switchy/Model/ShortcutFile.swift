import Foundation
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let switchyShortcuts = UTType(exportedAs: "dev.switchy.shortcuts")
}

nonisolated enum ShortcutFileError: LocalizedError {
    case unreadable, notShortcuts, newerVersion, empty

    var errorDescription: String? {
        switch self {
        case .unreadable: "The file could not be read."
        case .notShortcuts: "This file does not contain Switchy shortcuts."
        case .newerVersion: "This file was made by a newer version of Switchy."
        case .empty: "This file contains no shortcuts."
        }
    }
}

/// The `.switchyshortcuts` file: Controller shortcuts for one or more apps.
nonisolated struct ShortcutFile: Codable {
    var format = "switchy-shortcuts"
    var version = 1
    var apps: [AppShortcuts]

    init(apps: [AppShortcuts]) { self.apps = apps }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func read(_ url: URL) throws(ShortcutFileError) -> ShortcutFile {
        guard let data = try? Data(contentsOf: url) else { throw .unreadable }
        return try decode(data)
    }

    static func decode(_ data: Data) throws(ShortcutFileError) -> ShortcutFile {
        struct Header: Decodable { var format: String; var version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data),
              header.format == "switchy-shortcuts" else { throw .notShortcuts }
        guard header.version <= 1 else { throw .newerVersion }
        guard let file = try? JSONDecoder().decode(ShortcutFile.self, from: data) else { throw .notShortcuts }
        guard file.apps.contains(where: { !$0.shortcuts.isEmpty }) else { throw .empty }
        return file
    }

    /// Apps in the file replace the same apps in `existing`; everything else is kept.
    func merged(into existing: [AppShortcuts]) -> [AppShortcuts] {
        var result = existing
        for var app in apps {
            // Fresh identifiers, in case the same file is imported for two apps.
            app.shortcuts = app.shortcuts.map { ShortcutItem(name: $0.name, symbol: $0.symbol, combo: $0.combo) }
            if let index = result.firstIndex(where: { $0.bundleID == app.bundleID }) {
                result[index] = app
            } else {
                result.append(app)
            }
        }
        return result
    }
}
