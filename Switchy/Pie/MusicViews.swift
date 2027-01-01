import SwiftUI

struct MusicSlices: View {
    var model: PieModel
    var music: MusicController

    private var outer: Double { model.layout.outer }

    var body: some View {
        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
            let isSelected = index == model.selectedItem
            let angle = model.layout.slices[index].mid
            let command = MusicCommand(rawValue: item.id) ?? .playPause
            Image(systemName: symbol(for: command))
                .font(.system(size: outer * (command == .playPause ? 0.26 : command == .shuffle || command == .repeatMode ? 0.14 : 0.17), weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .opacity(isEnabled(command) ? 1 : 0.3)
                .overlay(alignment: .bottom) {
                    if isOn(command) {
                        Circle().fill(isSelected ? .white : .red).frame(width: outer * 0.035).offset(y: outer * 0.06)
                    }
                }
                .offset(x: model.layout.iconRadius * sin(angle), y: -model.layout.iconRadius * cos(angle))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(command == .playPause ? (music.isPlaying ? "Pause" : "Play") : item.title)
                .accessibilityValue(value(for: command))
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { item.run() }
        }
    }

    private func symbol(for command: MusicCommand) -> String {
        switch command {
        case .playPause: music.isPlaying ? "pause.fill" : "play.fill"
        case .repeatMode: music.state.repeatMode == .one ? "repeat.1" : "repeat"
        default: command.symbol
        }
    }

    private func isEnabled(_ command: MusicCommand) -> Bool {
        if command == .playPause { return music.status != .notInstalled }
        return music.status == .ready && !(command == .repeatMode && music.player == .doppler)
    }

    private func isOn(_ command: MusicCommand) -> Bool {
        switch command {
        case .shuffle: music.state.isShuffling
        case .repeatMode: music.state.repeatMode != .off
        default: false
        }
    }

    private func value(for command: MusicCommand) -> String {
        switch command {
        case .shuffle: music.state.isShuffling ? "On" : "Off"
        case .repeatMode:
            switch music.state.repeatMode {
            case .off: "Off"
            case .all: "All"
            case .one: "One"
            }
        default: ""
        }
    }
}

/// The record behind the controls: artwork in the middle, title and artist along its lower edge.
struct MusicRecord: View {
    var outer: Double
    var hole: Double
    var music: MusicController
    var spins: Bool

    @State private var turn = 0.0

    private var label: Double { hole * 0.94 }

    var body: some View {
        let caption = music.caption
        ZStack {
            Circle().fill(Color(white: 0.09))
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                for radius in stride(from: hole * 1.12, to: outer * 0.95, by: outer * 0.018) {
                    let groove = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                    context.stroke(groove, with: .color(.white.opacity(0.05)), lineWidth: 0.7)
                }
            }
            Circle().fill(AngularGradient(stops: [
                .init(color: .clear, location: 0.05), .init(color: .white.opacity(0.13), location: 0.13), .init(color: .clear, location: 0.21),
                .init(color: .clear, location: 0.29), .init(color: .white.opacity(0.13), location: 0.37), .init(color: .clear, location: 0.45),
            ], center: .center))
            CurvedText(text: caption.title, radius: outer * 0.86, size: outer * 0.095, weight: .semibold, color: .white)
            CurvedText(text: caption.subtitle, radius: outer * 0.7, size: outer * 0.08, weight: .medium, color: .white.opacity(0.6))
            artwork
        }
        .frame(width: outer * 1.96, height: outer * 1.96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(caption.title), \(caption.subtitle)")
        .task(id: music.isPlaying && spins) { await spin(music.isPlaying && spins) }
    }

    private var artwork: some View {
        ZStack {
            if let image = music.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                AngularGradient(colors: [.indigo, .teal, .indigo], center: .center)
                Image(systemName: "music.note").font(.system(size: label * 0.7)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(width: label * 2, height: label * 2)
        .clipShape(.circle)
        .rotationEffect(.degrees(turn))
        .overlay { Circle().fill(Color(white: 0.09)).frame(width: outer * 0.05) }
        .accessibilityIgnoresInvertColors()
    }

    private func spin(_ isSpinning: Bool) async {
        if isSpinning {
            while !Task.isCancelled {
                withAnimation(.linear(duration: 4)) { turn += 360 }
                try? await Task.sleep(for: .seconds(4))
            }
        } else if turn != 0 {
            withAnimation(spins ? .smooth(duration: 0.6) : nil) { turn = 0 }
        }
    }
}

/// Text along the bottom of a circle, reading left to right.
struct CurvedText: View {
    var text: String
    var radius: Double
    var size: Double
    var weight: Font.Weight
    var color: Color
    var maxAngle = 98.0 * .pi / 180

    var body: some View {
        Canvas { context, canvas in
            let font = Font.system(size: size, weight: weight)
            func glyphs(_ text: String) -> [(GraphicsContext.ResolvedText, Double)] {
                text.map { character in
                    let glyph = context.resolve(Text(String(character)).font(font).foregroundStyle(color))
                    return (glyph, glyph.measure(in: CGSize(width: 200, height: 200)).width)
                }
            }
            var line = glyphs(text)
            let limit = maxAngle * radius
            func length() -> Double { line.reduce(0) { $0 + $1.1 } }
            if length() > limit {
                let dots = glyphs("…")
                while !line.isEmpty, length() + dots[0].1 > limit { line.removeLast() }
                line += dots
            }
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            var position = -length() / 2
            for (glyph, width) in line {
                let angle = (position + width / 2) / radius   // from the bottom, positive to the right
                var copy = context
                copy.translateBy(x: center.x + radius * sin(angle), y: center.y + radius * cos(angle))
                copy.rotate(by: .radians(-angle))
                copy.draw(glyph, at: .zero)
                position += width
            }
        }
    }
}
