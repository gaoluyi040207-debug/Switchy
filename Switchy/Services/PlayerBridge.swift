import AppKit
import ScriptingBridge

nonisolated enum MusicCommand: String, CaseIterable, Sendable {
    // In the same order as the slices of `PieLayout.music`.
    case playPause, next, repeatMode, shuffle, previous

    var title: String {
        switch self {
        case .playPause: "Play or Pause"
        case .next: "Next"
        case .repeatMode: "Repeat"
        case .shuffle: "Shuffle"
        case .previous: "Previous"
        }
    }

    var symbol: String {
        switch self {
        case .playPause: "playpause.fill"
        case .next: "forward.end.fill"
        case .repeatMode: "repeat"
        case .shuffle: "shuffle"
        case .previous: "backward.end.fill"
        }
    }
}

nonisolated enum RepeatMode: Sendable { case off, all, one }

nonisolated struct PlayerState: Equatable, Sendable {
    var trackID = ""
    var title = ""
    var artist = ""
    var isPlaying = false
    var isShuffling = false
    var repeatMode = RepeatMode.off
}

nonisolated enum PlayerProblem: Error, Sendable { case notPermitted, notResponding }

/// The scripting commands and properties of all three players. Each supports only some of them.
@objc nonisolated private protocol ScriptedPlayer {
    @objc optional var playerState: UInt32 { get }
    @objc optional var currentTrack: SBObject { get }
    @objc optional func playpause()
    @objc optional func nextTrack()
    @objc optional func previousTrack()
    @objc optional func backTrack()
    // Apple Music and Doppler
    @objc optional var shuffleEnabled: Bool { get }
    @objc optional func setShuffleEnabled(_ value: Bool)
    // Apple Music
    @objc optional var songRepeat: UInt32 { get }
    @objc optional func setSongRepeat(_ value: UInt32)
    // Spotify
    @objc optional var shuffling: Bool { get }
    @objc optional func setShuffling(_ value: Bool)
    @objc optional var repeating: Bool { get }
    @objc optional func setRepeating(_ value: Bool)
}

@objc nonisolated private protocol ScriptedTrack {
    @objc optional var name: String { get }
    @objc optional var artist: String { get }
    @objc optional var artworkUrl: String { get }
    @objc optional var artwork: NSImage { get }
    @objc optional func artworks() -> SBElementArray
}

@objc nonisolated private protocol ScriptedArtwork {
    @objc optional var rawData: Any { get }
}

nonisolated extension SBApplication: ScriptedPlayer {}
nonisolated extension SBObject: ScriptedTrack, ScriptedArtwork {}

/// Talks to a music player. Requests can block until the player answers, so they run on their own queue.
actor PlayerBridge {
    nonisolated private let queue = DispatchSerialQueue(label: "dev.switchy.player", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var hasAnswered = false

    private static func code(_ text: StaticString) -> UInt32 {
        text.withUTF8Buffer { $0.reduce(0) { $0 << 8 | UInt32($1) } }
    }
    private let playing = code("kPSP")
    private let repeatOff = code("kRpO"), repeatOne = code("kRp1"), repeatAll = code("kAll")

    /// Throws if the last request failed, for example because the user has not allowed control.
    private func check(_ app: SBApplication) throws(PlayerProblem) {
        guard let error = app.lastError() as NSError? else { return }
        log.error("Player error \(error.code)")
        switch error.code {
        case -1743, -1744: throw .notPermitted
        case -600, -609, -1712: throw .notResponding
        default: break   // e.g. there is no current track
        }
    }

    private func application(_ player: PlayerID) throws(PlayerProblem) -> SBApplication {
        guard let app = SBApplication(bundleIdentifier: player.bundleID) else { throw .notResponding }
        // The first request waits while macOS asks the user for permission. In ticks, 60 a second.
        app.timeout = hasAnswered ? 3 * 60 : 120 * 60
        return app
    }

    func state(of player: PlayerID) throws(PlayerProblem) -> PlayerState {
        let app = try application(player)
        let scripted = app as ScriptedPlayer
        var state = PlayerState()
        state.isPlaying = scripted.playerState == playing
        try check(app)
        hasAnswered = true
        if let track = scripted.currentTrack as ScriptedTrack? {
            state.title = track.name ?? ""
            state.artist = track.artist ?? ""
            state.trackID = state.title + "\n" + state.artist
        }
        switch player {
        case .appleMusic:
            state.isShuffling = scripted.shuffleEnabled ?? false
            state.repeatMode = switch scripted.songRepeat {
            case repeatOne: .one
            case repeatAll: .all
            default: .off
            }
        case .spotify:
            state.isShuffling = scripted.shuffling ?? false
            state.repeatMode = scripted.repeating == true ? .all : .off
        case .doppler:
            state.isShuffling = scripted.shuffleEnabled ?? false
        }
        return state
    }

    func perform(_ command: MusicCommand, on player: PlayerID) throws(PlayerProblem) {
        let app = try application(player)
        let scripted = app as ScriptedPlayer
        switch command {
        case .playPause: scripted.playpause?()
        case .next: scripted.nextTrack?()
        case .previous:
            // Like the button in Music: go to the start of the song first, then to the one before.
            if player == .appleMusic { scripted.backTrack?() } else { scripted.previousTrack?() }
        case .shuffle:
            if player == .spotify {
                scripted.setShuffling?(!(scripted.shuffling ?? false))
            } else {
                scripted.setShuffleEnabled?(!(scripted.shuffleEnabled ?? false))
            }
        case .repeatMode:
            switch player {
            case .appleMusic:
                let next = switch scripted.songRepeat {
                case repeatOff: repeatAll
                case repeatAll: repeatOne
                default: repeatOff
                }
                scripted.setSongRepeat?(next)
            case .spotify: scripted.setRepeating?(!(scripted.repeating ?? false))
            case .doppler: break   // Doppler has no repeat command
            }
        }
        try check(app)
    }

    enum Artwork: Sendable { case data(Data), url(URL) }

    func artwork(of player: PlayerID) -> Artwork? {
        guard let app = try? application(player), let track = (app as ScriptedPlayer).currentTrack as ScriptedTrack? else { return nil }
        switch player {
        case .appleMusic:
            guard let first = track.artworks?().firstObject as? SBObject else { return nil }
            let raw = (first as ScriptedArtwork).rawData
            let data = raw as? Data ?? (raw as? NSAppleEventDescriptor)?.data
            return data.map(Artwork.data)
        case .spotify: return track.artworkUrl.flatMap(URL.init(string:)).map(Artwork.url)
        case .doppler: return track.artwork?.tiffRepresentation.map(Artwork.data)
        }
    }
}
