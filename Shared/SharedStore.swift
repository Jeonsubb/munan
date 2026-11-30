import Foundation

/// 앱과 위젯이 함께 읽는 값(예매한 공연 요약). App Group을 쓸 수 없는 환경에서는 표준 UserDefaults로 대체되며,
/// 그 경우 위젯에는 공연 정보 없이 주차 현황만 표시된다.
struct BookedPerformanceSummary: Codable, Hashable, Sendable {
    var performanceID: String
    var title: String
    var venueName: String?
    var date: Date?
    /// 혼잡도 이력으로 계산한 추천 도착 시각(시). 근거가 부족하면 nil.
    var recommendedArrivalHour: Int?
    var recommendedLot: String?
}

struct SharedStore: @unchecked Sendable {
    private static let bookedKey = "bookedPerformanceSummary"
    private let defaults: UserDefaults
    let isShared: Bool

    init(appGroupID: String? = AppConfig.current.appGroupID) {
        if let appGroupID, let shared = UserDefaults(suiteName: appGroupID) {
            defaults = shared
            isShared = true
        } else {
            defaults = .standard
            isShared = false
        }
    }

    var booked: BookedPerformanceSummary? {
        get {
            guard let data = defaults.data(forKey: Self.bookedKey) else { return nil }
            return try? JSONDecoder().decode(BookedPerformanceSummary.self, from: data)
        }
        nonmutating set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.bookedKey)
            } else {
                defaults.removeObject(forKey: Self.bookedKey)
            }
        }
    }
}
