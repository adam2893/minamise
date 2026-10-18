import UIKit
import UserNotifications

/// Local completion notification for encodes that finish while the app is in
/// the background. No server, no tracking — the system schedules it on-device.
@MainActor
enum EncodeNotifications {

    /// Ask once; the toggle itself lives in system Settings afterwards.
    static func requestAuthorizationIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    /// Skips the notification while the app is active — the result is already
    /// on screen, and a banner would just repeat it.
    static func postCompletion(message: String) {
        guard UIApplication.shared.applicationState != .active else { return }

        let content = UNMutableNotificationContent()
        content.title = "Minamise"
        content.body = message
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
