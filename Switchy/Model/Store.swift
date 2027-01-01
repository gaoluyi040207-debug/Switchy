import Foundation
import Observation
import os

nonisolated let log = Logger(subsystem: "dev.switchy.Switchy", category: "app")

/// Holds the settings and writes them to disk shortly after each change.
@Observable final class Store {
    var config: Config {
        didSet {
            guard config != oldValue else { return }
            onChange?(oldValue, config)
            scheduleSave()
        }
    }
    @ObservationIgnored var onChange: ((_ old: Config, _ new: Config) -> Void)?
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    static var defaultFile: URL {
        URL.applicationSupportDirectory.appending(path: "Switchy/config.json")
    }

    init(file: URL = Store.defaultFile) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else {
            config = Config()
            return
        }
        do {
            config = try JSONDecoder().decode(Config.self, from: data)
        } catch {
            log.error("Settings file is damaged, starting fresh: \(error)")
            let damaged = file.deletingPathExtension().appendingPathExtension("damaged.json")
            try? FileManager.default.removeItem(at: damaged)
            try? FileManager.default.moveItem(at: file, to: damaged)
            config = Config()
        }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        pendingSave?.cancel()
        write(config, to: file)
    }

    /// Kept next to the settings so an unwanted import can be undone.
    func backUpBeforeImport() {
        write(config, to: file.deletingPathExtension().appendingPathExtension("before-import.json"))
    }

    private func write(_ config: Config, to url: URL) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(config).write(to: url, options: .atomic)
        } catch {
            log.error("Could not save settings: \(error)")
        }
    }
}
