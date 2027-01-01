import CoreGraphics
import Testing
@testable import Switchy

struct MenuSessionTests {
    func session(_ mode: BindingMode, count: Int = 4, origin: Int? = nil, pointer: CGVector = .zero) -> MenuSession {
        MenuSession(layout: .even(count, outer: 150), mode: mode, origin: origin, pointer: pointer)
    }

    @Test func releaseOverASliceChoosesIt() {
        var menu = session(.hold)
        menu.pointerMoved(to: offset(90, 100))
        #expect(menu.released() == .commit(1))
    }

    @Test func releaseWithoutASelectionCancels() {
        var menu = session(.hold)
        #expect(menu.released() == .dismiss)
        menu.pointerMoved(to: offset(90, 100))
        menu.pointerMoved(to: offset(90, 10))
        #expect(menu.released() == .dismiss)
    }

    @Test func fastFlickPastTheRingStillCountsWhenHolding() {
        var menu = session(.hold)
        menu.pointerMoved(to: offset(180, 900))
        #expect(menu.released() == .commit(2))
    }

    @Test func outsideTheRingSelectsNothingWhenPressing() {
        var menu = session(.press)
        menu.pointerMoved(to: offset(180, 900))
        #expect(menu.confirm() == .dismiss)
    }

    @Test func pointerFarFromACentredRingSelectsNothingUntilItArrives() {
        var menu = session(.hold, pointer: offset(90, 600))
        menu.pointerMoved(to: offset(90, 500))
        #expect(menu.target == nil)
        menu.pointerMoved(to: offset(90, 100))
        #expect(menu.target == .item(1))
    }

    @Test func nothingIsSelectedBeforeThePointerMoves() {
        var menu = session(.hold, pointer: offset(90, 100))   // the ring was pushed in from a screen edge
        menu.pointerMoved(to: offset(90, 101))
        #expect(menu.target == nil)
        menu.pointerMoved(to: offset(90, 110))
        #expect(menu.target == .item(1))
    }

    @Test func tabCyclesFromTheCurrentAppAndWraps() {
        var menu = session(.press, origin: 2)
        menu.step(1); #expect(menu.target == .item(3))
        menu.step(1); #expect(menu.target == .item(0))
        menu.step(-1); #expect(menu.target == .item(3))
        var fresh = session(.press)
        fresh.step(1); #expect(fresh.target == .item(0))
        var backwards = session(.press)
        backwards.step(-1); #expect(backwards.target == .item(3))
    }

    @Test func restingPointerDoesNotOverrideTheKeyboard() {
        var menu = session(.press)
        menu.pointerMoved(to: offset(0, 100))
        menu.step(1)
        menu.pointerMoved(to: offset(0, 101))
        #expect(menu.target == .item(1))
        menu.pointerMoved(to: offset(0, 110))
        #expect(menu.target == .item(0))
    }

    @Test func settingsButtonWorksOnlyOnceShown() {
        for mode in BindingMode.allCases {
            var menu = session(mode)
            menu.pointerMoved(to: offset(45, 180))
            #expect(menu.target != .settings)
            menu.showsGear = true
            menu.pointerMoved(to: offset(45, 180))
            #expect(menu.target == .settings)
            #expect(menu.confirm() == .openSettings)
        }
    }

    @Test func clickingWhileHoldingDoesNotRunTheActionTwice() {
        var menu = session(.hold)
        menu.pointerMoved(to: offset(0, 100))
        #expect(menu.confirm() == .commit(0))
        #expect(menu.released() == .dismiss)
        menu.pointerMoved(to: offset(90, 100))
        #expect(menu.released() == .commit(1))
    }

    @Test func emptyMenuIsSafe() {
        var menu = session(.press, count: 0)
        menu.step(1); menu.move(.up); menu.pointerMoved(to: offset(10, 100))
        #expect(menu.confirm() == .dismiss)
    }
}
