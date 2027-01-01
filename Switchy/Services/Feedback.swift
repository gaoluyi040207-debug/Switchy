import AppKit
import AVFAudio

/// Sounds and trackpad taps. All sounds are generated here, so there are no audio files to license.
final class Feedback {
    private let store: Store
    private let speaker = Speaker()

    init(store: Store) { self.store = store }

    func opened() { play(.opened) }

    func selected(_ index: Int) {
        if store.config.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        play(store.config.sound == .playful ? .note(index) : .tick)
    }

    func committed() {
        if store.config.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        play(.committed)
    }

    nonisolated enum Sound: Hashable { case opened, tick, note(Int), committed }

    private func play(_ sound: Sound) {
        guard store.config.sound != .off else { return }
        Task { await speaker.play(sound) }
    }

    /// A pentatonic scale, so any order of slices sounds pleasant.
    nonisolated static func frequency(ofNote index: Int) -> Double {
        let steps = [0, 2, 4, 7, 9]
        let position = max(0, index) % 15
        return 392 * pow(2, Double(steps[position % 5] + 12 * (position / 5)) / 12)
    }

    nonisolated static func wave(for sound: Sound) -> Data {
        switch sound {
        case .opened: tone(from: 330, to: 520, seconds: 0.09, decay: 35, volume: 0.10)
        case .tick: tone(from: 1500, to: 1100, seconds: 0.03, decay: 160, volume: 0.12)
        case .note(let index): tone(from: frequency(ofNote: index), to: frequency(ofNote: index), seconds: 0.28, decay: 16, volume: 0.13)
        case .committed: tone(from: 620, to: 880, seconds: 0.11, decay: 30, volume: 0.13)
        }
    }

    /// A 16-bit mono WAV file holding one decaying tone.
    private nonisolated static func tone(from start: Double, to end: Double, seconds: Double, decay: Double, volume: Double) -> Data {
        let rate = 44_100.0
        let count = Int(seconds * rate)
        var data = Data()
        func append(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: "RIFF".utf8); append(UInt32(36 + count * 2)); data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1)); append(UInt32(rate)); append(UInt32(rate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: "data".utf8); append(UInt32(count * 2))
        var phase = 0.0
        for sample in 0..<count {
            let time = Double(sample) / rate, progress = Double(sample) / Double(count)
            phase += 2 * .pi * (start + (end - start) * progress) / rate
            let fade = min(1, time / 0.002) * exp(-decay * time) * min(1, (1 - progress) * 10)
            append(Int16((sin(phase) + 0.25 * sin(2 * phase)) / 1.25 * fade * volume * Double(Int16.max)))
        }
        return data
    }
}

/// Starting the audio hardware can take hundreds of milliseconds, so it never happens on the main thread.
private actor Speaker {
    nonisolated private let queue = DispatchSerialQueue(label: "dev.switchy.sound", qos: .userInteractive)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private var players: [Feedback.Sound: AVAudioPlayer] = [:]

    func play(_ sound: Feedback.Sound) {
        guard let player = players[sound] ?? (try? AVAudioPlayer(data: Feedback.wave(for: sound))) else { return }
        players[sound] = player
        player.currentTime = 0
        player.play()
    }
}
