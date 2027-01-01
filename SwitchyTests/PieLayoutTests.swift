import SwiftUI
import Testing
@testable import Switchy

func offset(_ degrees: Double, _ distance: Double) -> CGVector {
    CGVector(dx: distance * sin(degrees * .pi / 180), dy: -distance * cos(degrees * .pi / 180))
}

struct PieLayoutTests {
    @Test(arguments: 1...30) func everySliceIsHitAtItsMiddleAndEdges(count: Int) {
        let layout = PieLayout.even(count, outer: 150)
        let span = 360.0 / Double(count)
        for index in 0..<count {
            for part in [-0.49, 0, 0.49] {
                #expect(layout.slice(at: offset((Double(index) + part) * span, 100)) == index)
            }
        }
    }

    @Test func holeAndOutsideSelectNothing() {
        let layout = PieLayout.even(6, outer: 150)
        #expect(layout.slice(at: offset(0, 53)) == nil)
        #expect(layout.slice(at: offset(0, 55)) == 0)
        #expect(layout.slice(at: offset(0, 151), limit: 150) == nil)
        #expect(layout.slice(at: offset(0, 2000)) == 0)
        #expect(PieLayout.even(0, outer: 150).slice(at: offset(0, 100)) == nil)
    }

    @Test func selectionDoesNotFlickerOnAnEdge() {
        let layout = PieLayout.even(4, outer: 150)
        #expect(layout.slice(at: offset(46, 100), current: 0) == 0)
        #expect(layout.slice(at: offset(44, 100), current: 1) == 1)
        #expect(layout.slice(at: offset(48, 100), current: 0) == 1)
    }

    @Test(arguments: [(0.0, 0), (44, 0), (-44, 0), (60, 1), (100, 2), (250, 3), (300, 4)])
    func musicSlices(degrees: Double, index: Int) {
        #expect(PieLayout.music(outer: 150).slice(at: offset(degrees, 100)) == index)
    }

    @Test func musicTitleAreaSelectsNothing() {
        #expect(PieLayout.music(outer: 150).slice(at: offset(180, 100)) == nil)
    }

    @Test func arrowKeysReachEverySliceAndStop() {
        let layout = PieLayout.even(8, outer: 150)
        #expect(layout.slice(from: nil, towards: .right) == 2)
        #expect(layout.slice(from: 0, towards: .right) == 1)
        #expect(layout.slice(from: 1, towards: .right) == 2)
        #expect(layout.slice(from: 2, towards: .right) == 2)
        #expect(layout.slice(from: 2, towards: .left) != 2)
        #expect(PieLayout.even(0, outer: 150).slice(from: nil, towards: .up) == nil)
        #expect(PieLayout.even(1, outer: 150).slice(from: 0, towards: .down) == 0)
    }

    @Test(arguments: [13, 18, 24, 30]) func crowdedIconsKeepTheirOrder(count: Int) {
        let layout = PieLayout.even(count, outer: 150)
        for selected in 0..<count {
            let angles = layout.iconAngles(selected: selected, iconSize: 45)
            #expect(angles[selected] == layout.slices[selected].mid)
            for step in 1..<count {
                let a = angles[(selected + step - 1) % count], b = angles[(selected + step) % count]
                let gap = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
                #expect((gap < 0 ? gap + 2 * .pi : gap) < .pi)
            }
        }
    }

    @Test func ringStaysOnScreen() {
        let area = CGRect(x: 0, y: 75, width: 1512, height: 874)
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 1512, y: 982), CGPoint(x: 0, y: 982), CGPoint(x: 1512, y: 0)] {
            let center = PieLayout.clamp(center: corner, size: 312, in: area)
            #expect(area.contains(CGRect(x: center.x - 156, y: center.y - 156, width: 312, height: 312)))
        }
        #expect(PieLayout.clamp(center: CGPoint(x: 700, y: 500), size: 312, in: area) == CGPoint(x: 700, y: 500))
    }

    @Test(arguments: [1, 2, 3, 5, 12, 40]) func wedgesStayInsideTheirSliceAndRing(count: Int) {
        let layout = PieLayout.even(count, outer: 150)
        let rect = CGRect(x: 0, y: 0, width: 300, height: 300)
        for slice in layout.slices {
            let path = PieWedge(slice: slice, hole: layout.hole, outer: 150, inset: 4.5, corner: 8).path(in: rect)
            #expect(!path.isEmpty)
            #expect(rect.contains(path.boundingRect))
            let middle = CGPoint(x: 150 + 102 * sin(slice.mid), y: 150 - 102 * cos(slice.mid))
            #expect(path.contains(middle))
            #expect(!path.contains(CGPoint(x: 150, y: 150)))
        }
    }
}
