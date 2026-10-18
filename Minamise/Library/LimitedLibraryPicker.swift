import Photos
import UIKit

@MainActor
enum LimitedLibraryPicker {
    static func present() {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
            let root = scene.keyWindow?.rootViewController else {
            return
        }

        var presenter = root
        while let next = presenter.presentedViewController {
            presenter = next
        }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: presenter)
    }
}
