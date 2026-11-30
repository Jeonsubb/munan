import Foundation

/// 실시간 주차현황(공공데이터포털 15168686) 응답.
/// 2026-11-30에 실제 호출로 확인한 응답 본문은 `[{"parking_sum":1054}]` 형태의 JSON이며,
/// 동2문·남2문·북2문 주차구역을 합산한 주차대수 하나만 제공한다(문별 대수와 전체 주차면 수는 제공하지 않는다).
struct ParkingRealtime: Codable, Hashable, Sendable {
    let parkedCount: Int
    let fetchedAt: Date
}

enum ParkingAPIError: Error, Equatable {
    case missingKey
    case badStatus(Int)
    case unparsable
}

struct ParkingAPIClient: Sendable {
    static let endpoint = "https://www.ksponco.or.kr/online/main/parkingorsApi.do"

    let apiKey: String?
    var session: URLSession = .shared

    func fetch() async throws -> ParkingRealtime {
        guard let apiKey, var components = URLComponents(string: Self.endpoint) else { throw ParkingAPIError.missingKey }
        components.queryItems = [URLQueryItem(name: "apiKey", value: apiKey)]
        guard let url = components.url else { throw ParkingAPIError.missingKey }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ParkingAPIError.badStatus(http.statusCode)
        }
        guard let count = Self.parseParkedCount(data) else { throw ParkingAPIError.unparsable }
        return ParkingRealtime(parkedCount: count, fetchedAt: Date())
    }

    /// 응답 본문에서 `parking_sum` 값을 읽는다.
    /// 포털 메타데이터에는 XML로 적혀 있지만 실제 응답은 JSON이므로 JSON을 먼저 시도하고,
    /// 형식이 바뀐 경우를 대비해 XML 태그와 `키:값` 형태도 함께 처리한다.
    static func parseParkedCount(_ data: Data) -> Int? {
        if let object = try? JSONSerialization.jsonObject(with: data) {
            let first: Any? = (object as? [Any])?.first ?? object
            if let dict = first as? [String: Any], let value = dict["parking_sum"] {
                if let number = value as? Int { return number >= 0 ? number : nil }
                if let text = value as? String, let number = Int(text.trimmingCharacters(in: .whitespaces)) { return number >= 0 ? number : nil }
            }
        }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let patterns = [#"<parking_sum>\s*(\d+)\s*</parking_sum>"#, #""?parking_sum"?\s*[:=]\s*"?(\d+)"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            if let match = regex.firstMatch(in: text, range: range), let r = Range(match.range(at: 1), in: text) {
                return Int(text[r])
            }
        }
        return nil
    }
}
