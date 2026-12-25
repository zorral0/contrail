import SwiftUI

/// Moves the flights between the bottom of the window and its left side.
struct MoveButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.canMove) private var can
    var body: some View {
        if can {
            let t = model.atSide ? "Move to the bottom" : "Move to the side"
            Button { withAnimation(still ? nil : .panel) { model.atSide.toggle() } } label: { RoundIcon(name: model.atSide ? "rectangle.bottomthird.inset.filled" : "sidebar.left") }
                .accessibilityLabel(t).help(t + " (⌘\\)").keyboardShortcut("\\")
        }
    }
}
private struct CanMoveKey: EnvironmentKey { static let defaultValue = false }
private struct LowKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var canMove: Bool { get { self[CanMoveKey.self] } set { self[CanMoveKey.self] = newValue } }
    /// The box is down to a quarter of the window, with room for one flight.
    var low: Bool { get { self[LowKey.self] } set { self[LowKey.self] = newValue } }
}
