import BackgroundTasks
import Foundation
import UserNotifications

/// 관심 공연장에 새 공연이 올라오면 알린다. 서버가 없으므로 기기에서 공연 목록을 이전 목록과 비교해 로컬 알림을 보낸다.
/// 공공데이터에는 "예매 시작 시각"이 없어서, 알림의 기준은 예매 개시가 아니라 공연 데이터에 새 공연이 나타난 시점이다.
@MainActor
@Observable
final class TicketWatcher {
    nonisolated static let backgroundTaskID = "com.jeonsubb.InsideMap.ticketcheck"
    nonisolated static let category = "NEW_PERFORMANCE"
    nonisolated static let bookAction = "BOOK"
    /// 한 번에 보내는 알림의 최대 개수(데이터가 한꺼번에 갱신될 때 알림이 쏟아지지 않게 한다)
    nonisolated static let maxNotificationsPerCheck = 3

    private static let followedKey = "ticketWatch.followedVenues"
    private static let seenKey = "ticketWatch.seenPerformanceIDs"
    private let defaults: UserDefaults
    /// 이미 끝난 공연도 알릴지 여부. 시험에서만 켠다(번들 샘플의 공연이 모두 지난 날짜이기 때문).
    private let includePast: Bool
    private(set) var followed: Set<String>

    init(defaults: UserDefaults = .standard, includePast: Bool = false) {
        self.defaults = defaults
        self.includePast = includePast
        followed = Set(defaults.stringArray(forKey: Self.followedKey) ?? [])
    }

    private var seen: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.seenKey) ?? []) }
        set { defaults.set(Array(newValue), forKey: Self.seenKey) }
    }

    func isFollowing(_ venueID: String) -> Bool { followed.contains(venueID) }

    /// 알림을 켜면 지금 목록에 있는 공연은 모두 "이미 본 것"으로 기록하고, 그 뒤에 새로 나타난 공연만 알린다.
    func setFollowing(_ venueID: String, _ on: Bool, current: [Performance]) async {
        if on {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            followed.insert(venueID)
            seen = seen.union(current.map(\.id))
        } else {
            followed.remove(venueID)
        }
        defaults.set(Array(followed), forKey: Self.followedKey)
    }

    /// 새로 나타난 공연 가운데 알릴 것을 고른다(순수 계산).
    static func detect(current: [Performance], seen: Set<String>, followed: Set<String>, now: Date, includePast: Bool,
                       calendar: Calendar = .seoul) -> [Performance] {
        let today = calendar.startOfDay(for: now)
        return current.filter { performance in
            guard !seen.contains(performance.id), let venueID = performance.venueID, followed.contains(venueID) else { return false }
            if includePast { return true }
            guard let end = performance.endDate ?? performance.startDate else { return false }
            return calendar.startOfDay(for: end) >= today
        }
    }

    /// 목록을 비교해 새 공연을 알리고, 본 목록을 갱신한다. 알린 공연 수를 돌려준다.
    @discardableResult
    func check(_ current: [Performance], venueName: (String?) -> String?) async -> Int {
        guard !current.isEmpty else { return 0 }
        let fresh = Self.detect(current: current, seen: seen, followed: followed, now: Date(), includePast: includePast)
        seen = seen.union(current.map(\.id))
        for performance in fresh.prefix(Self.maxNotificationsPerCheck) {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "새 공연: \(performance.title)")
            let parts = [venueName(performance.venueID) ?? performance.venueText, performance.dateText.isEmpty ? nil : performance.dateText]
            content.body = parts.compactMap { $0 }.joined(separator: " · ")
            content.sound = .default
            content.categoryIdentifier = Self.category
            var info: [String: String] = ["performanceID": performance.id]
            if let url = performance.detailURL { info["bookingURL"] = url.absoluteString }
            content.userInfo = info
            let request = UNNotificationRequest(identifier: "new-" + performance.id, content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
            try? await UNUserNotificationCenter.current().add(request)
        }
        return min(fresh.count, Self.maxNotificationsPerCheck)
    }

    /// 앱이 닫혀 있을 때도 가끔 확인하도록 시스템에 요청한다. 실제 실행 시점은 iOS가 정한다.
    static func scheduleBackgroundCheck() {
        let request = BGAppRefreshTaskRequest(identifier: backgroundTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
