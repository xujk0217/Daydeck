import Foundation
import UserNotifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    // The notification centre traps when the process is not running from an app bundle.
    private let center = Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil

    private override init() {
        super.init()
        center?.delegate = self
    }

    /// Asked when a timer starts, so the prompt has an obvious reason.
    func prepare() {
        center?.requestAuthorization(options: [.alert]) { _, _ in }
    }

    func send(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        center?.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
