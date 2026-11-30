import Foundation

/// 주차장 혼잡도 정보(15164156)의 혼잡도 등급. 원본 값은 "원활", "혼잡", "만차" 세 가지다.
enum CongestionLevel: String, Codable, Sendable, CaseIterable, Comparable {
    case smooth = "원활"
    case busy = "혼잡"
    case full = "만차"

    var rank: Int {
        switch self {
        case .smooth: return 0
        case .busy: return 1
        case .full: return 2
        }
    }

    static func < (lhs: CongestionLevel, rhs: CongestionLevel) -> Bool { lhs.rank < rhs.rank }
}

struct CongestionRecord: Codable, Hashable, Sendable {
    var seq: Int
    var lotId: Int
    var lot: String
    var level: CongestionLevel
    /// yyyy-MM-dd
    var date: String
    /// 원본 등록시간의 시(時). 분과 초 자리에는 등록일의 월과 일이 들어 있어 사용하지 않는다.
    var hour: Int

    func weekday(calendar: Calendar = .seoul) -> Int? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let d = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        return calendar.component(.weekday, from: d)
    }
}

/// 요일·시간대별 혼잡 경향 한 칸.
struct CongestionBucket: Hashable, Sendable, Identifiable {
    var weekday: Int
    var hour: Int
    var counts: [CongestionLevel: Int]

    var id: String { "\(weekday)-\(hour)" }
    var total: Int { counts.values.reduce(0, +) }

    func share(_ level: CongestionLevel) -> Double {
        total == 0 ? 0 : Double(counts[level] ?? 0) / Double(total)
    }

    /// 기록이 가장 많은 등급. 동률이면 더 혼잡한 쪽을 택한다(보수적으로 안내하기 위함).
    var dominant: CongestionLevel? {
        counts.filter { $0.value > 0 }.max { a, b in a.value == b.value ? a.key < b.key : a.value < b.value }?.key
    }
}

enum CongestionAnalysis {
    /// 표본이 이 수보다 적은 칸은 "기록 부족"으로 표시한다.
    static let minimumSamples = 3

    static func buckets(_ records: [CongestionRecord], lot: String? = nil, calendar: Calendar = .seoul) -> [CongestionBucket] {
        var table: [String: CongestionBucket] = [:]
        for record in records where lot == nil || record.lot == lot {
            guard let weekday = record.weekday(calendar: calendar) else { continue }
            let key = "\(weekday)-\(record.hour)"
            var bucket = table[key] ?? CongestionBucket(weekday: weekday, hour: record.hour, counts: [:])
            bucket.counts[record.level, default: 0] += 1
            table[key] = bucket
        }
        return table.values.sorted { ($0.weekday, $0.hour) < ($1.weekday, $1.hour) }
    }

    /// 해당 요일에 "혼잡" 이상 기록이 절반을 넘기 시작하는 가장 이른 시각의 한 시간 전을 추천 도착 시각으로 본다.
    /// 근거가 되는 기록이 부족하면 nil을 돌려준다.
    ///
    /// 등록시간이 0~5시인 기록은 계산에서 뺀다. 원본에 0시로 찍힌 기록(2026-06-06 00:06:06, 여러 주차구역이 동시에 만차)이 있는데,
    /// 시각이 빠진 채 한꺼번에 등록된 것으로 보이며 그대로 쓰면 "0시 이전 도착"이라는 쓸모없는 추천이 나온다.
    static let earliestPlausibleHour = 6

    static func recommendedArrivalHour(_ records: [CongestionRecord], weekday: Int, before latestHour: Int? = nil,
                                       calendar: Calendar = .seoul) -> Int? {
        let day = buckets(records, calendar: calendar)
            .filter { $0.weekday == weekday && $0.total >= minimumSamples && $0.hour >= earliestPlausibleHour }
        guard !day.isEmpty else { return nil }
        let crowded = day.filter { $0.share(.busy) + $0.share(.full) > 0.5 }.map(\.hour).min()
        guard let crowded else { return nil }
        let hour = max(crowded - 1, 0)
        if let latestHour { return min(hour, latestHour) }
        return hour
    }

    static func lots(in records: [CongestionRecord]) -> [String] {
        Array(Set(records.map(\.lot))).sorted { a, b in a.compare(b, options: .numeric) == .orderedAscending }
    }
}
