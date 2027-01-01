import AppKit
import Observation

/// What the Music Remote shows. It follows the player only while the remote is visible.
@Observable final class MusicController {
    enum Status: Equatable { case connecting, ready, notInstalled, notRunning, notPermitted, notResponding }

    private(set) var player = PlayerID.appleMusic
    private(set) var state = PlayerState()
    private(set) var artwork: NSImage?
    private(set) var status = Status.connecting

    @ObservationIgnored private var bridge = PlayerBridge()
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var artworkTrack: String?

    var isPlaying: Bool { status == .ready && state.isPlaying }

    var caption: (title: String, subtitle: String) {
        switch status {
        case .ready: state.title.isEmpty ? (player.name, "Nothing playing") : (state.title, state.artist)
        case .notRunning: (player.name, "Press play to open")
        case .notInstalled: (player.name, "Not installed")
        case .connecting: (player.name, "Connecting…")
        case .notPermitted: ("Permission needed", "Press play to fix")
        case .notResponding: (player.name, "Not responding")
        }
    }

    func start(_ player: PlayerID) {
        stop()
        if player != self.player {
            self.player = player
            state = PlayerState()
            status = .connecting
            bridge = PlayerBridge()   // the old one may still be waiting for an answer
            artwork = nil
            artworkTrack = nil
        }
        updates = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        updates?.cancel()
        updates = nil
    }

    private var runningApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID).first { !$0.isTerminated }
    }

    func refresh() async {
        let player = player, bridge = bridge
        guard runningApp != nil else {
            // Asking a closed player anything would launch it.
            let isInstalled = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) != nil
            status = isInstalled ? .notRunning : .notInstalled
            state = PlayerState()
            artwork = nil
            artworkTrack = nil
            return
        }
        if status == .notRunning || status == .notInstalled { status = .connecting }
        do {
            let new = try await bridge.state(of: player)
            guard player == self.player else { return }
            if status != .ready { status = .ready }
            if state != new { state = new }
            if artworkTrack != new.trackID { await loadArtwork(for: new.trackID, player: player) }
        } catch {
            guard player == self.player else { return }
            status = error == .notPermitted ? .notPermitted : .notResponding
        }
    }

    private func loadArtwork(for track: String, player: PlayerID) async {
        artworkTrack = track
        let data: Data? = switch await bridge.artwork(of: player) {
        case .data(let data): data
        case .url(let url) where url.scheme == "https": try? await URLSession.shared.data(from: url).0
        default: nil
        }
        // The track may have changed while its artwork was loading.
        guard artworkTrack == track, player == self.player else { return }
        artwork = data.flatMap(NSImage.init(data:))
    }

    func perform(_ command: MusicCommand) {
        switch status {
        case .notInstalled: return NSSound.beep()
        case .connecting: return NSSound.beep()
        case .notPermitted where command == .playPause: return Permissions.openAutomationSettings()
        case .notRunning where command != .playPause: return NSSound.beep()
        default: break
        }
        if player == .doppler, command == .repeatMode { return NSSound.beep() }
        let player = player, bridge = bridge
        Task {
            do {
                if runningApp == nil { try await launch(player) }
                try await bridge.perform(command, on: player)
            } catch PlayerProblem.notPermitted {
                status = .notPermitted
            } catch {
                log.error("Music command failed: \(error)")
                NSSound.beep()
            }
            // Players need a moment before they report the change.
            for delay in [50, 400] where updates != nil {
                try? await Task.sleep(for: .milliseconds(delay))
                await refresh()
            }
        }
    }

    private func launch(_ player: PlayerID) async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        try await Task.sleep(for: .seconds(2))
    }

    /// For tests and the Settings preview when no player is available.
    func show(_ state: PlayerState, artwork: NSImage?) {
        self.state = state
        self.artwork = artwork
        status = .ready
    }
}
