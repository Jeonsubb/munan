import Foundation
import UserNotifications

/// 예매한 공연 당일의 로컬 알림. 서버 없이 기기에서만 예약한다.
@MainActor
final class NotificationScheduler: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
        let book = UNNotificationAction(identifier: TicketWatcher.bookAction, title: String(localized: "예매 페이지 열기"), options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: TicketWatcher.category, actions: [book], intentIdentifiers: [])])
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func authorizationGranted() async -> Bool {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    /// 공연 당일 알림을 예약한다. 알림 본문의 추천 도착 시각은 예약 시점에 혼잡도 이력으로 계산한 값이다.
    /// 로컬 알림은 발송 시점에 내용을 바꿀 수 없으므로, 당일의 실시간 주차 상황은 알림을 눌러 앱이나 위젯에서 확인한다.
    @discardableResult
    func scheduleDayOf(summary: BookedPerformanceSummary, calendar: Calendar = .seoul) async -> Date? {
        guard let date = summary.date else { return nil }
        guard await requestAuthorization() else { return nil }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "오늘 공연: \(summary.title)")
        content.body = Self.body(for: summary)
        content.sound = .default
        content.userInfo = ["performanceID": summary.performanceID]

        // 추천 도착 시각 2시간 전에 알린다. 추천 시각이 없으면 오전 9시에 알린다.
        let hour = max((summary.recommendedArrivalHour ?? 11) - 2, 7)
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = hour
        components.minute = 0
        components.timeZone = calendar.timeZone
        guard let fireDate = calendar.date(from: components), fireDate > .now else { return nil }
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: Self.identifier(summary.performanceID), content: content, trigger: trigger)
        try? await center.add(request)
        return fireDate
    }

    func cancel(performanceID: String) {
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier(performanceID)])
    }

    /// 알림 문구를 미리 확인하기 위한 시험 발송(설정 화면과 시연에서 사용).
    func sendPreview(summary: BookedPerformanceSummary, after seconds: TimeInterval = 4) async -> Bool {
        guard await requestAuthorization() else { return false }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "오늘 공연: \(summary.title)")
        content.body = Self.body(for: summary)
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(seconds, 1), repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: "preview-" + UUID().uuidString, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }

    static func body(for summary: BookedPerformanceSummary) -> String {
        var parts: [String] = []
        if let hour = summary.recommendedArrivalHour {
            parts.append(String(localized: "주차 혼잡 이력 기준 추천 도착 시각은 \(hour)시 이전입니다."))
        } else {
            parts.append(String(localized: "이 요일의 주차 혼잡 기록이 부족해 추천 도착 시각을 계산하지 못했습니다."))
        }
        if let lot = summary.recommendedLot {
            parts.append(String(localized: "가까운 주차장: \(lot)"))
        }
        parts.append(String(localized: "지금 주차 상황은 앱에서 확인하세요."))
        return parts.joined(separator: " ")
    }

    private static func identifier(_ performanceID: String) -> String { "booked-" + performanceID }

    /// 알림을 눌렀을 때: (공연 id, 바로 열 예매 주소)
    var onOpen: ((String, String?) -> Void)?

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let id = info["performanceID"] as? String else { return }
        let booking = response.actionIdentifier == TicketWatcher.bookAction ? info["bookingURL"] as? String : nil
        await MainActor.run { self.onOpen?(id, booking) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
