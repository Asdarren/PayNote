import Foundation
import UserNotifications

enum NotificationManager {
  static let monthlyBalanceReviewIdentifier = "monthly-balance-review"

  static func updateMonthlyBalanceReminder(enabled: Bool) async throws {
    if enabled {
      let center = UNUserNotificationCenter.current()
      let settings = await center.notificationSettings()
      let granted =
        settings.authorizationStatus == .notDetermined
        ? try await center.requestAuthorization(options: [.alert, .sound])
        : settings.authorizationStatus == .authorized
          || settings.authorizationStatus == .provisional
      guard granted else { throw ReminderError.permissionDenied }
      try await scheduleMonthlyBalanceReminder()
    } else {
      UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [
        monthlyBalanceReviewIdentifier
      ])
    }
  }

  private static func scheduleMonthlyBalanceReminder() async throws {
    var components = DateComponents()
    components.day = 1
    components.hour = 9
    components.minute = 0

    let content = UNMutableNotificationContent()
    content.title = "该更新总资产了"
    content.body = "请核对并更新你当前拥有的总金额。"
    content.sound = .default
    content.userInfo = ["url": "paynote://balance-review"]

    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
    let request = UNNotificationRequest(
      identifier: monthlyBalanceReviewIdentifier, content: content, trigger: trigger)

    try await UNUserNotificationCenter.current().add(request)
  }

  static func isAuthorized() async -> Bool {
    let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    return status == .authorized || status == .provisional
  }
}

enum ReminderError: LocalizedError {
  case permissionDenied
  var errorDescription: String? { "通知权限尚未开启，请在系统设置中允许 PayNote 发送通知。" }
}

enum PendingBalanceReview {
  private static let key = "pendingBalanceReview"

  static func mark() {
    UserDefaults.standard.set(true, forKey: key)
  }

  static func consume() -> Bool {
    let pending = UserDefaults.standard.bool(forKey: key)
    UserDefaults.standard.removeObject(forKey: key)
    return pending
  }
}

final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
  static let shared = AppNotificationDelegate()
  static let balanceReviewNotification = Notification.Name("balanceReviewNotification")

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.notification.request.identifier
      == NotificationManager.monthlyBalanceReviewIdentifier
    {
      PendingBalanceReview.mark()
      NotificationCenter.default.post(name: Self.balanceReviewNotification, object: nil)
    }
    completionHandler()
  }
}
