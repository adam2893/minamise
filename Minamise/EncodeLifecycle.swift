import Foundation
import UIKit

/// Keeps the device awake and requests background execution time while an
/// encode is in flight. Long AV1 jobs especially need this so the screen
/// doesn't lock mid-encode and iOS doesn't suspend the process immediately
/// when the user switches apps.
///
/// Note: `beginBackgroundTask` only buys a few minutes after backgrounding —
/// it is not unlimited background processing. For multi-hour AV1 encodes the
/// user should keep the app foregrounded; we still disable the idle timer.
@MainActor
final class EncodeLifecycle {

    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var isActive = false

    /// Call when encoding starts.
    func begin(name: String = "Minamise.Encode") {
        guard !isActive else { return }
        isActive = true

        // Prevent auto-lock during long software encodes (AV1).
        UIApplication.shared.isIdleTimerDisabled = true

        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            // Expiration handler — must end the task promptly.
            Task { @MainActor in
                self?.end()
            }
        }
    }

    /// Call when encoding finishes, fails, or is cancelled.
    func end() {
        guard isActive else { return }
        isActive = false

        UIApplication.shared.isIdleTimerDisabled = false

        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

}
