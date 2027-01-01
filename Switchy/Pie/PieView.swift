import AppKit
import SwiftUI

struct PieView: View {
    var model: PieModel
    var music: MusicController
    /// True for the live menu, which blurs whatever is behind its window.
    var blursDesktop: Bool
    var forcesReducedMotion: Bool
    var onActivate: (MenuSession.Target) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var avoidsColor
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    static let iconRatio = 0.37   // app icons have a transparent margin; the visible tile is about 0.30
    static let marginRatio = 0.3  // room for the shadow and the Settings button

    private var outer: Double { model.layout.outer }
    private var hole: Double { model.layout.hole }
    private var inset: Double { outer * 0.03 }
    private var reducesMotion: Bool { systemReducesMotion || forcesReducedMotion }
    private var isMusic: Bool { model.kind == .music }

    var body: some View {
        ZStack {
            background
            if isMusic || model.kind == .controller { faintSlices }
            highlight
            Group {
                if isMusic {
                    MusicSlices(model: model, music: music)
                } else if model.kind == .controller {
                    shortcutItems
                } else {
                    iconItems
                }
            }
            .scaleEffect(model.isExpanded || reducesMotion ? 1 : 0.8)
            center
            if model.showsGear { gear }
        }
        .frame(width: outer * 2 * (1 + Self.marginRatio), height: outer * 2 * (1 + Self.marginRatio))
        .animation(reducesMotion ? nil : .spring(response: 0.25, dampingFraction: 0.72), value: model.isExpanded)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.kind.title)
    }

    // MARK: Ring

    private var ringShape: AnyShape {
        isMusic
            ? AnyShape(PieWedge(slice: PieSlice(mid: 0, span: 248 * .pi / 180), hole: hole, outer: outer, inset: 0, corner: outer * 0.05))
            : AnyShape(Donut(hole: hole, outer: outer))
    }

    @ViewBuilder private var background: some View {
        ringShape.fill(.black)
            .shadow(color: .black.opacity(0.35), radius: outer * 0.09, y: outer * 0.04)
            .overlay { ringShape.fill(.black).blendMode(.destinationOut) }
            .compositingGroup()
        if isMusic { MusicRecord(outer: outer, hole: hole, music: music, spins: !reducesMotion) }
        BlurredShape(shape: ringShape, blursDesktop: blursDesktop)
        ringShape.stroke(contrast == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.white.opacity(0.35)), lineWidth: 1)
    }

    private func wedge(_ slice: PieSlice) -> PieWedge {
        PieWedge(slice: slice, hole: hole, outer: outer, inset: inset, corner: outer * 0.055)
    }

    private var faintSlices: some View {
        ForEach(model.layout.slices.indices, id: \.self) { index in
            wedge(model.layout.slices[index]).fill(.primary.opacity(contrast == .increased ? 0.12 : 0.05))
        }
    }

    @ViewBuilder private var highlight: some View {
        if case .item(let index) = model.target, model.layout.slices.indices.contains(index) {
            let shape = wedge(model.layout.slices[index])
            shape.fill(Color.accentColor.opacity(0.9))
                .overlay { if avoidsColor || contrast == .increased { shape.stroke(.primary, lineWidth: 2) } }
                .transaction { $0.animation = nil }
        }
    }

    // MARK: Items

    private var iconItems: some View {
        let size = outer * Self.iconRatio
        let angles = model.layout.iconAngles(selected: model.selectedItem, iconSize: size * 0.82)
        let isCrowded = (model.layout.slices.first?.span ?? 7) < size * 0.82 * 1.12 / model.layout.iconRadius
        return ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
            let isSelected = index == model.selectedItem
            PieIcon(icon: item.icon, size: size)
                .scaleEffect(isSelected && isCrowded ? 1.2 : 1)
                .offset(x: model.layout.iconRadius * sin(angles[index]), y: -model.layout.iconRadius * cos(angles[index]))
                .zIndex(isSelected ? 1 : 0)
                .animation(reducesMotion ? nil : .spring(response: 0.25, dampingFraction: 0.75), value: model.selectedItem)
                .pieAccessibility(item, isSelected: isSelected) { onActivate(.item(index)) }
        }
    }

    private var isCompact: Bool { model.items.count > 8 }

    private var shortcutItems: some View {
        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
            let isSelected = index == model.selectedItem
            let angle = model.layout.slices[index].mid
            VStack(spacing: outer * 0.02) {
                PieIcon(icon: item.icon, size: outer * 0.17)
                if !isCompact {
                    Text(item.title).font(.system(size: outer * 0.082, weight: .semibold))
                    Text(item.detail ?? "").font(.system(size: outer * 0.075, weight: .medium)).opacity(isSelected ? 0.8 : 0.5)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: outer * (model.items.count > 6 ? 0.42 : 0.56))
            .offset(x: model.layout.iconRadius * sin(angle), y: -model.layout.iconRadius * cos(angle))
            .pieAccessibility(item, isSelected: isSelected) { onActivate(.item(index)) }
        }
    }

    // MARK: Centre

    @ViewBuilder private var center: some View {
        if let icon = model.centerIcon, model.message == nil {
            Image(nsImage: icon).resizable().interpolation(.high)
                .frame(width: outer * 0.5, height: outer * 0.5)
                .rotation3DEffect(.degrees(reducesMotion ? 0 : model.tilt.dx * 22), axis: (0, 1, 0), perspective: 0.6)
                .rotation3DEffect(.degrees(reducesMotion ? 0 : -model.tilt.dy * 22), axis: (1, 0, 0), perspective: 0.6)
                .animation(.smooth(duration: 0.15), value: model.tilt)
                .accessibilityHidden(true)
                .accessibilityIgnoresInvertColors()
        }
        if let message = model.message {
            Text(message)
                .font(.system(size: outer * 0.08, weight: .medium))
                .multilineTextAlignment(.center)
                .padding(outer * 0.06)
                .background(.regularMaterial, in: .rect(cornerRadius: outer * 0.07))
                .frame(width: outer * 1.1)
        } else if let index = model.selectedItem, !isMusic, model.centerIcon == nil || isCompact {
            let item = model.items[index]
            Text([item.title, item.detail].compactMap(\.self).joined(separator: "  "))
                .font(.system(size: outer * 0.08, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, outer * 0.06)
                .padding(.vertical, outer * 0.035)
                .background(.regularMaterial, in: .rect(cornerRadius: outer * 0.055))
                .overlay { RoundedRectangle(cornerRadius: outer * 0.055).stroke(.primary.opacity(0.15), lineWidth: 0.5) }
                .frame(maxWidth: outer * 0.95)
                .environment(\.colorScheme, colorScheme == .dark ? .light : .dark)
                .accessibilityHidden(true)
        }
    }

    private var gear: some View {
        let radius = model.layout.gearRadius
        let isSelected = model.target == .settings
        return Image(systemName: "gearshape.fill")
            .font(.system(size: radius * 0.95))
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: radius * 2, height: radius * 2)
            .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.regularMaterial), in: .circle)
            .overlay { Circle().stroke(.white.opacity(0.35), lineWidth: 1) }
            .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
            .offset(x: model.layout.gearCenter.dx, y: model.layout.gearCenter.dy)
            .transition(.scale.combined(with: .opacity))
            .accessibilityLabel("Settings")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onActivate(.settings) }
    }
}

struct PieIcon: View {
    var icon: PieItem.Icon
    var size: Double

    var body: some View {
        switch icon {
        case .image(let image):
            Image(nsImage: image).resizable().interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityIgnoresInvertColors()
        case .symbol(let name):
            Image(systemName: name).resizable().scaledToFit()
                .fontWeight(.medium)
                .frame(width: size, height: size)
        }
    }
}

extension View {
    func pieAccessibility(_ item: PieItem, isSelected: Bool, action: @escaping () -> Void) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityValue(item.detail ?? "")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, action)
    }
}

/// Native blur cut to a shape. SwiftUI materials cannot blur what is behind the window.
struct BlurredShape: NSViewRepresentable {
    var shape: AnyShape
    var blursDesktop: Bool

    final class MaskedView: NSVisualEffectView {
        var shape: AnyShape? { didSet { needsLayout = true } }

        override func layout() {
            super.layout()
            guard let shape, bounds.width > 0 else { return }
            maskImage = NSImage(size: bounds.size, flipped: true) { rect in
                NSColor.black.setFill()
                NSBezierPath(cgPath: shape.path(in: rect).cgPath).fill()
                return true
            }
        }
    }

    func makeNSView(context: Context) -> MaskedView {
        let view = MaskedView()
        view.material = .popover
        view.state = .active
        view.blendingMode = blursDesktop ? .behindWindow : .withinWindow
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: MaskedView, context: Context) { view.shape = shape }
}
