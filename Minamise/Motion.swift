import SwiftUI

/// Subtle default motion that turns itself off when Reduce Motion is enabled.
extension View {
    func subtleAnimation<V: Equatable>(_ value: V) -> some View {
        modifier(SubtleAnimation(value: value))
    }
}

private struct SubtleAnimation<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .snappy(duration: 0.25), value: value)
    }
}
