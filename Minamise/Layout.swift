import SwiftUI

extension View {
    /// Keeps long forms readable on iPad while filling iPhone widths.
    func readableWidth(_ maxWidth: CGFloat = 720) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .background(Color(.systemGroupedBackground))
    }
}
