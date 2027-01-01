import AppKit
import Observation

struct PieItem: Identifiable {
    enum Icon {
        case image(NSImage)
        case symbol(String)
    }

    var id: String
    var title: String
    /// The key combination, shown by the Controller.
    var detail: String?
    var icon: Icon
    var run: () -> Void
}

/// What a pie menu shows. The live menu and the Settings preview each have one.
@Observable final class PieModel {
    var kind = MenuKind.switcher
    var layout = PieLayout.even(0, outer: 150)
    var items: [PieItem] = []
    var target: MenuSession.Target?
    var showsGear = false
    var isExpanded = true
    /// Shown in the centre by the Controller.
    var centerIcon: NSImage?
    /// Shown when there is nothing to choose from.
    var message: String?
    /// Pointer direction from the centre, -1...1 on each axis.
    var tilt = CGVector.zero

    var selectedItem: Int? {
        if case .item(let index) = target, items.indices.contains(index) { index } else { nil }
    }
}
