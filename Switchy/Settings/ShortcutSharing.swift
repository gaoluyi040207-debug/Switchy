import AppKit

enum ShortcutSharing {
    static func export(_ apps: [AppShortcuts], name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.switchyShortcuts]
        panel.nameFieldStringValue = "\(name) Shortcuts"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ShortcutFile(apps: apps).encoded().write(to: url, options: .atomic)
        } catch {
            alert("The shortcuts could not be exported.", error.localizedDescription)
        }
    }

    static func chooseImport(into store: Store) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.switchyShortcuts, .json]
        panel.prompt = "Import"
        if panel.runModal() == .OK, let url = panel.url { importFile(url, into: store) }
    }

    static func importFile(_ url: URL, into store: Store) {
        do {
            let file = try ShortcutFile.read(url)
            let replaced = file.apps.filter { app in store.config.controller.contains { $0.bundleID == app.bundleID && !$0.shortcuts.isEmpty } }
            let question = NSAlert()
            question.messageText = "Import shortcuts for \(file.apps.map(\.name).formatted(.list(type: .and)))?"
            question.informativeText = replaced.isEmpty
                ? "They will be added to the Controller."
                : "This replaces your current shortcuts for \(replaced.map(\.name).formatted(.list(type: .and)))."
            question.addButton(withTitle: "Import")
            question.addButton(withTitle: "Cancel")
            guard question.runModal() == .alertFirstButtonReturn else { return }
            store.backUpBeforeImport()
            store.config.controller = file.merged(into: store.config.controller)
        } catch {
            alert("The shortcuts could not be imported.", error.localizedDescription)
        }
    }

    private static func alert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
