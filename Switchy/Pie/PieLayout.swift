import SwiftUI

/// Angles are radians, 0 at 12 o'clock, clockwise. Offsets are from the ring's centre, y down.
nonisolated struct PieSlice: Equatable, Sendable {
    var mid: Double
    var span: Double
}

nonisolated enum PieDirection: Double, Sendable {
    case up = 0, right = 90, down = 180, left = 270
}

/// The ring's geometry. Selection depends only on this, never on where icons are drawn:
/// icons move while the pointer does, and hit-testing them would make the selection flicker.
nonisolated struct PieLayout: Equatable, Sendable {
    static let holeRatio = 0.36
    static let iconRatio = 0.68
    static let gearRatio = 1.2
    static let gearRadiusRatio = 0.145

    var outer: Double
    var slices: [PieSlice]

    var hole: Double { outer * Self.holeRatio }
    var iconRadius: Double { outer * Self.iconRatio }
    var gearRadius: Double { outer * Self.gearRadiusRatio }
    var gearCenter: CGVector {
        let distance = outer * Self.gearRatio / 2.squareRoot()
        return CGVector(dx: distance, dy: -distance)
    }

    static func even(_ count: Int, outer: Double) -> PieLayout {
        let span = count > 0 ? 2 * .pi / Double(count) : 0
        return PieLayout(outer: outer, slices: (0..<max(0, count)).map { PieSlice(mid: Double($0) * span, span: span) })
    }

    /// Play, next, repeat, shuffle, previous. The bottom stays open for the track title.
    static func music(outer: Double) -> PieLayout {
        func slice(_ from: Double, _ to: Double) -> PieSlice {
            PieSlice(mid: (from + to) / 2 * .pi / 180, span: (to - from) * .pi / 180)
        }
        return PieLayout(outer: outer, slices: [slice(-45, 45), slice(45, 90), slice(90, 124), slice(236, 270), slice(270, 315)])
    }

    /// The slice under `offset`. `current` stays selected until the pointer is clearly past its
    /// edge, so a pointer resting on a boundary cannot make the selection flip back and forth.
    func slice(at offset: CGVector, current: Int? = nil, limit: Double = .infinity) -> Int? {
        let distance = hypot(offset.dx, offset.dy)
        guard distance >= hole, distance <= limit else { return nil }
        let angle = atan2(offset.dx, -offset.dy)
        if let current, slices.indices.contains(current) {
            let slice = slices[current]
            if Self.distance(angle, slice.mid) <= slice.span / 2 + min(0.035, slice.span * 0.15) { return current }
        }
        return slices.firstIndex { Self.distance(angle, $0.mid) <= $0.span / 2 + 1e-9 }
    }

    func isOverGear(_ offset: CGVector) -> Bool {
        hypot(offset.dx - gearCenter.dx, offset.dy - gearCenter.dy) <= gearRadius
    }

    /// Arrow keys move one slice at a time towards the pressed direction.
    func slice(from current: Int?, towards direction: PieDirection) -> Int? {
        guard !slices.isEmpty else { return nil }
        let target = direction.rawValue * .pi / 180
        func gap(_ index: Int) -> Double { Self.distance(slices[index].mid, target) }
        guard let current, slices.indices.contains(current) else {
            return slices.indices.min { gap($0) < gap($1) }
        }
        let next = (current + 1) % slices.count
        let previous = (current + slices.count - 1) % slices.count
        let best = gap(previous) < gap(next) - 1e-9 ? previous : next
        return gap(best) < gap(current) - 1e-9 ? best : current
    }

    /// Icon angles. When icons are too crowded to fit, neighbours slide away from the selected one.
    func iconAngles(selected: Int?, iconSize: Double) -> [Double] {
        let base = slices.map(\.mid)
        guard let selected, let span = slices.first?.span else { return base }
        let needed = iconSize * 1.12 / iconRadius
        guard span < needed else { return base }
        let count = slices.count
        return base.indices.map { index in
            var steps = index - selected
            if steps > count / 2 { steps -= count }
            if steps < -(count - 1) / 2 { steps += count }
            guard steps != 0 else { return base[index] }
            let falloff = max(0, 1 - Double(abs(steps) - 1) / 4)
            return base[index] + (steps > 0 ? 1 : -1) * (needed - span) * falloff
        }
    }

    /// Shortest distance between two angles.
    static func distance(_ a: Double, _ b: Double) -> Double {
        abs(atan2(sin(a - b), cos(a - b)))
    }

    /// Keeps a square of `size` around `center` inside `area`.
    static func clamp(center: CGPoint, size: Double, in area: CGRect) -> CGPoint {
        CGPoint(x: min(max(center.x, area.minX + size / 2), area.maxX - size / 2),
                y: min(max(center.y, area.minY + size / 2), area.maxY - size / 2))
    }
}
