import Foundation

/// The rules of one open pie menu, free of any UI so every path can be tested.
nonisolated struct MenuSession: Sendable {
    enum Target: Equatable, Sendable { case item(Int), settings }
    enum Outcome: Equatable, Sendable { case none, dismiss, openSettings, commit(Int) }

    let layout: PieLayout
    let mode: BindingMode
    /// Where Tab starts counting from, e.g. the current app in the Switcher.
    let origin: Int?
    var showsGear = false
    private(set) var target: Target?

    private var pointer: CGVector
    /// Set while the pointer has not moved since opening or since the last key press.
    private var restingPoint: CGVector?
    /// The pointer has been over the ring, so a fast flick past its edge still counts.
    private var hasEntered = false
    private var clicked: Target?

    init(layout: PieLayout, mode: BindingMode, origin: Int? = nil, pointer: CGVector = .zero) {
        self.layout = layout
        self.mode = mode
        self.origin = origin
        self.pointer = pointer
        restingPoint = pointer
        hasEntered = hypot(pointer.dx, pointer.dy) <= layout.outer
    }

    var selectedItem: Int? {
        if case .item(let index) = target { index } else { nil }
    }

    mutating func pointerMoved(to offset: CGVector) {
        pointer = offset
        if let rest = restingPoint {
            guard hypot(offset.dx - rest.dx, offset.dy - rest.dy) > 3 else { return }
            restingPoint = nil
        }
        if hypot(offset.dx, offset.dy) <= layout.outer { hasEntered = true }
        if showsGear, layout.isOverGear(offset) {
            select(.settings)
        } else {
            let reachesOutside = mode == .hold && hasEntered
            let index = layout.slice(at: offset, current: selectedItem, limit: reachesOutside ? .infinity : layout.outer)
            select(index.map(Target.item))
        }
    }

    mutating func step(_ amount: Int) {
        let count = layout.slices.count
        guard count > 0 else { return }
        let start = selectedItem ?? origin ?? (amount > 0 ? -1 : 0)
        selectWithKeyboard(((start + amount) % count + count) % count)
    }

    mutating func move(_ direction: PieDirection) {
        guard let index = layout.slice(from: selectedItem, towards: direction) else { return }
        selectWithKeyboard(index)
    }

    private mutating func selectWithKeyboard(_ index: Int) {
        restingPoint = pointer
        select(.item(index))
    }

    private mutating func select(_ new: Target?) {
        if new != target { clicked = nil }
        target = new
    }

    /// A click or the Return key.
    mutating func confirm() -> Outcome {
        clicked = target
        return outcome
    }

    /// The held shortcut was let go. A slice that was already clicked is not triggered twice.
    func released() -> Outcome {
        target != nil && target == clicked ? .dismiss : outcome
    }

    private var outcome: Outcome {
        switch target {
        case .item(let index): .commit(index)
        case .settings: .openSettings
        case nil: .dismiss
        }
    }
}
