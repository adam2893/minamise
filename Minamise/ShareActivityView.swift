import SwiftUI
import UIKit

struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// Thin UIActivityViewController wrapper for exporting the diagnostics file.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Appearance mode
