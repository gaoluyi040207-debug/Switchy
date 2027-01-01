import SwiftUI

nonisolated struct Donut: Shape {
    var hole: Double
    var outer: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
        path.closeSubpath()
        path.move(to: CGPoint(x: center.x + hole, y: center.y))
        path.addArc(center: center, radius: hole, startAngle: .degrees(360), endAngle: .zero, clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// One slice with rounded corners and an even gap to its neighbours.
nonisolated struct PieWedge: Shape {
    var slice: PieSlice
    var hole: Double
    var outer: Double
    var inset: Double
    var corner: Double

    func path(in rect: CGRect) -> Path {
        if slice.span >= 2 * .pi - 0.001 {   // a single item fills the ring without a seam
            return Donut(hole: hole + inset, outer: outer - inset).path(in: rect)
        }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let inner = hole + inset, edge = outer - inset, half = slice.span / 2
        let sine = sin(min(half, .pi / 2))
        let roomiest = max(0, (inner * sine - inset / 2) / (1 + sine))
        let radius = min(corner, roomiest, (edge - inner) / 2 - 0.5)
        let gap = inset / 2 + radius

        // Draw a smaller slice, then thicken it with round joins to get the rounded corners.
        func halfAngle(at r: Double) -> Double { half - asin(min(1, gap / r)) }
        func angle(_ value: Double) -> Angle { .radians(slice.mid + value - .pi / 2) }
        let r0 = inner + radius, r1 = edge - radius
        var path = Path()
        path.addArc(center: center, radius: r1, startAngle: angle(-halfAngle(at: r1)), endAngle: angle(halfAngle(at: r1)), clockwise: false)
        path.addArc(center: center, radius: r0, startAngle: angle(halfAngle(at: r0)), endAngle: angle(-halfAngle(at: r0)), clockwise: true)
        path.closeSubpath()
        guard radius > 0 else { return path }
        return path.union(path.strokedPath(StrokeStyle(lineWidth: 2 * radius, lineJoin: .round)))
    }
}
