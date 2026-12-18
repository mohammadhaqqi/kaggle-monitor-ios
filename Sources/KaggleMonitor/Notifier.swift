import Foundation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

/// Local notifications, made on the phone itself (no server involved).
enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// `thread` groups the notifications of one account together on the lock screen.
    static func post(title: String, body: String, url: String, thread: String = "kaggle") {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = thread
        content.userInfo = ["url": url]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// The number on the app icon: finished / stopped marks you haven't looked at yet.
    static func setBadge(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
    }
}

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    /// Show the banner even while the app is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// Tapping a notification opens that notebook on Kaggle.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) {
            #if canImport(UIKit)
            DispatchQueue.main.async { UIApplication.shared.open(url) }
            #endif
        }
        completionHandler()
    }
}
