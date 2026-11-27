import Foundation
import UserNotifications

/// Local notifications only: the phone posts them to itself when Bluetooth
/// wakes the app in the background. There is no server and no push.
final class Notifier {
    func requestPermission(completion: @escaping () -> Void = {}) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    /// Whether iOS itself is blocking notifications for the app.
    func checkBlocked(completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let blocked = settings.authorizationStatus == .denied
            DispatchQueue.main.async {
                completion(blocked)
            }
        }
    }

    func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func clear() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
