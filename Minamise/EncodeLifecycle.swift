import BackgroundTasks
import Foundation
import UIKit

/// Keeps the device awake and requests background execution time while an
/// encode is in flight. Long AV1 jobs especially need this so the screen
/// doesn't lock mid-encode and iOS doesn't suspend the process immediately
/// when the user switches apps.
///
/// `beginBackgroundTask` only buys a short time after backgrounding. On iOS 26
/// and later, long encodes also ask for a continued processing task, which keeps
/// running with a system progress display. On older systems the user should keep
/// the app open for very long encodes.
@MainActor
final class EncodeLifecycle {

    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var isActive = false
    private var continuedIdentifier: String?
    private var continuedTask: BGTask?
    private var fraction = 0.0

    /// Call when encoding starts. `onExpire` runs when iOS or the user stops the
    /// continued task, and must cancel the encode.
    func begin(
        name: String = "Minamise.Encode",
        isLong: Bool = false,
        onExpire: @escaping @MainActor () -> Void = {}
    ) {
        guard !isActive else { return }
        isActive = true
        fraction = 0

        // Prevent auto-lock during long software encodes (AV1).
        UIApplication.shared.isIdleTimerDisabled = true

        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            // Expiration handler — must end the assertion promptly.
            MainActor.assumeIsolated { self?.endAssertion() }
        }
        if isLong { requestContinuedProcessing(onExpire: onExpire) }
    }

    /// Overall progress, 0...1. iOS stops a continued task that reports none.
    func update(_ newFraction: Double) {
        fraction = max(fraction, min(1, newFraction))
        reportProgress()
    }

    /// Call when encoding finishes, fails, or is cancelled.
    func end(success: Bool = true) {
        guard isActive else { return }
        isActive = false
        UIApplication.shared.isIdleTimerDisabled = false
        endContinuedTask(success: success)
        endAssertion()
    }

    private func endAssertion() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func endContinuedTask(success: Bool) {
        continuedTask?.expirationHandler = nil
        continuedTask?.setTaskCompleted(success: success)
        continuedTask = nil
        continuedIdentifier = nil
    }

    private func reportProgress() {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let task = continuedTask as? BGContinuedProcessingTask {
            task.progress.totalUnitCount = 1000
            task.progress.completedUnitCount = Int64(fraction * 1000)
        }
        #endif
    }

    private func requestContinuedProcessing(onExpire: @escaping @MainActor () -> Void) {
        // The iOS 26 SDK is needed to build this; older Xcode versions skip it.
        #if compiler(>=6.2)
        guard #available(iOS 26.0, *), let bundleID = Bundle.main.bundleIdentifier else { return }
        // Matches the wildcard in BGTaskSchedulerPermittedIdentifiers. An identifier
        // may only be registered once, so every run needs its own.
        let identifier = "\(bundleID).encode.\(UUID().uuidString)"
        continuedIdentifier = identifier

        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, self.isActive, self.continuedIdentifier == identifier else {
                    task.setTaskCompleted(success: true)
                    return
                }
                self.continuedTask = task
                task.expirationHandler = { [weak self] in
                    DispatchQueue.main.async {
                        guard let self, self.continuedIdentifier == identifier else { return }
                        self.endContinuedTask(success: false)
                        // In the foreground the encode can carry on without the task.
                        if UIApplication.shared.applicationState != .active { onExpire() }
                    }
                }
                self.reportProgress()
            }
        }
        guard registered else { return }

        let request = BGContinuedProcessingTaskRequest(
            identifier: identifier,
            title: "Minamise",
            subtitle: String(localized: "Working…")
        )
        // Start now or not at all: a queued task could begin after the encode ends.
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            Diagnostics.info("Continued processing unavailable", category: .encode, metadata: [
                "detail": error.localizedDescription,
            ])
        }
        #endif
    }
}
