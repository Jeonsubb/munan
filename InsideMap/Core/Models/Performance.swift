import Foundation

/// 데이터가 어디에서 왔는지. 화면에 반드시 함께 표시한다.
enum DataOrigin: Hashable, Sendable {
    case live
    case cache(Date)
    case sample

    var isSample: Bool { self == .sample }
}

/// 저장소가 돌려주는 값과 그 출처.
struct Loaded<Value: Sendable>: Sendable {
    var value: Value
    var origin: DataOrigin
    var datasets: [DatasetInfo]
    var fetchedAt: Date
    /// 실시간 호출이 실패해 대체 데이터를 쓴 경우 그 이유.
    var fallbackReason: String?
}

struct Performance: Hashable, Sendable, Identifiable, Codable {
    var id: String
    var title: String
    /// 원본 데이터의 날짜 문자열 그대로.
    var dateText: String
    var startDate: Date?
    var endDate: Date?
    /// 원본 데이터의 장소 문자열. 영문 공연정보에는 장소 항목이 없다.
    var venueText: String?
    /// 장소 문자열 또는 제목에 공연장 이름이 명시된 경우에만 채운다.
    var venueID: String?
    var artist: String?
    var imageURL: URL?
    var detailURL: URL?
    var datasetID: String

    func isOngoing(on day: Date, calendar: Calendar = .seoul) -> Bool {
        guard let startDate else { return false }
        let end = endDate ?? startDate
        let d = calendar.startOfDay(for: day)
        return calendar.startOfDay(for: startDate) <= d && d <= calendar.startOfDay(for: end)
    }

    func overlaps(from: Date, to: Date, calendar: Calendar = .seoul) -> Bool {
        guard let startDate else { return false }
        let end = endDate ?? startDate
        return calendar.startOfDay(for: startDate) <= calendar.startOfDay(for: to)
            && calendar.startOfDay(for: end) >= calendar.startOfDay(for: from)
    }
}

extension Calendar {
    /// 공연 일정과 혼잡도 이력은 모두 한국 표준시 기준이다.
    static let seoul: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        calendar.locale = Locale(identifier: "ko_KR")
        calendar.firstWeekday = 2
        return calendar
    }()
}

enum PerformanceDateParser {
    /// "2008-12-13(토) 7:00 / 2008-12-14(일) 6:00", "2009- 11- 14(토) 7:30", "2019-04-12 / 2019-04-14" 같은
    /// 자유 형식 문자열에서 날짜를 모두 찾아 가장 이른 날과 가장 늦은 날을 돌려준다.
    static func range(in text: String, calendar: Calendar = .seoul) -> (start: Date, end: Date)? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{4})\s*[-./]\s*(\d{1,2})\s*[-./]\s*(\d{1,2})"#) else { return nil }
        let ns = text as NSString
        var dates: [Date] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let y = Int(ns.substring(with: match.range(at: 1))),
                  let m = Int(ns.substring(with: match.range(at: 2))),
                  let d = Int(ns.substring(with: match.range(at: 3))),
                  (1900...2100).contains(y), (1...12).contains(m), (1...31).contains(d),
                  let date = calendar.date(from: DateComponents(year: y, month: m, day: d)) else { continue }
            dates.append(date)
        }
        guard let first = dates.min(), let last = dates.max() else { return nil }
        return (first, last)
    }
}
