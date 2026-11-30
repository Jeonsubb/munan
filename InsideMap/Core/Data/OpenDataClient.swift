import Foundation

enum OpenDataError: Error, Equatable {
    case missingKey
    case badStatus(Int)
    case unparsable
    case empty
}

/// 공공데이터포털 파일데이터 API(api.odcloud.kr)와 문화공공데이터광장 API(api.kcisa.kr) 호출.
///
/// 검증 상태(2026-11-30 기준):
/// - 엔드포인트와 필드는 각 포털의 명세(Swagger 정의, 출력값 상세표)와 공식 미리보기 응답으로 확인했다.
/// - 개인 인증키가 없어 실제 호출 응답은 확인하지 못했다. 그래서 응답 해석은 필드 이름의 변형을 허용하도록 작성했고,
///   해석에 실패하면 저장소가 번들 샘플로 대체한다.
struct OpenDataClient: Sendable {
    var session: URLSession = .shared

    // MARK: api.odcloud.kr

    /// `GET https://api.odcloud.kr/api/{식별자}/v1/{uddi}?page=1&perPage=1000&serviceKey=...`
    /// 응답: `{"page":1,"perPage":..,"totalCount":..,"currentCount":..,"matchCount":..,"data":[{...}]}`
    func odcloudRows(identifier: String, uddi: String, serviceKey: String?, perPage: Int = 1000) async throws -> [[String: String]] {
        guard let serviceKey else { throw OpenDataError.missingKey }
        let base = "https://api.odcloud.kr/api/\(identifier)/v1/\(uddi)"
        guard var components = URLComponents(string: base) else { throw OpenDataError.unparsable }
        components.percentEncodedQueryItems = [
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "perPage", value: String(perPage)),
            URLQueryItem(name: "returnType", value: "JSON"),
            URLQueryItem(name: "serviceKey", value: Self.encodeKey(serviceKey)),
        ]
        guard let url = components.url else { throw OpenDataError.unparsable }
        let data = try await get(url)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["data"] as? [[String: Any]] else { throw OpenDataError.unparsable }
        if rows.isEmpty { throw OpenDataError.empty }
        return rows.map { row in row.mapValues { Self.string($0) } }
    }

    // MARK: api.kcisa.kr

    /// `GET https://api.kcisa.kr/openapi/service/rest/meta/KSCperf?serviceKey=...&numOfRows=..&pageNo=..`
    /// 응답: `response.body.items.item[]` (JSON 요청 시). 항목 필드는 title, spatial, temporalCoverage 등.
    func kcisaItems(path: String, serviceKey: String?, rows: Int = 100, page: Int = 1) async throws -> [[String: String]] {
        guard let serviceKey else { throw OpenDataError.missingKey }
        guard var components = URLComponents(string: "https://api.kcisa.kr/openapi/" + path) else { throw OpenDataError.unparsable }
        components.percentEncodedQueryItems = [
            URLQueryItem(name: "serviceKey", value: Self.encodeKey(serviceKey)),
            URLQueryItem(name: "numOfRows", value: String(rows)),
            URLQueryItem(name: "pageNo", value: String(page)),
        ]
        guard let url = components.url else { throw OpenDataError.unparsable }
        let data = try await get(url, accept: "application/json")
        let items = Self.parseKcisaItems(data)
        if items.isEmpty { throw OpenDataError.empty }
        return items
    }

    /// JSON과 XML 두 형식을 모두 해석한다.
    static func parseKcisaItems(_ data: Data) -> [[String: String]] {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let response = object["response"] as? [String: Any],
           let body = response["body"] as? [String: Any],
           let items = body["items"] as? [String: Any] {
            if let list = items["item"] as? [[String: Any]] {
                return list.map { $0.mapValues { string($0) } }
            }
            if let single = items["item"] as? [String: Any] {
                return [single.mapValues { string($0) }]
            }
        }
        let parser = XMLParser(data: data)
        let delegate = ItemXMLDelegate()
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    // MARK: 공통

    private func get(_ url: URL, accept: String? = nil) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw OpenDataError.badStatus(http.statusCode)
        }
        return data
    }

    /// 공공데이터포털 인증키에는 `+`, `/`, `=`가 들어 있어 직접 퍼센트 인코딩해야 한다. 이미 인코딩된 키는 그대로 둔다.
    static func encodeKey(_ key: String) -> String {
        if key.contains("%") { return key }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
    }

    static func string(_ value: Any) -> String {
        switch value {
        case let text as String: return decodeEntities(text)
        case let number as NSNumber: return number.stringValue
        case is NSNull: return ""
        default: return "\(value)"
        }
    }

    /// 문화공공데이터광장 응답에는 `&#35;40;`처럼 이중으로 인코딩된 문자 참조가 섞여 있다(공식 미리보기에서 확인).
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        for _ in 0..<3 {
            var next = result
            for (entity, replacement) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#x2F;", "/"), ("&apos;", "'")] {
                next = next.replacingOccurrences(of: entity, with: replacement)
            }
            if let regex = try? NSRegularExpression(pattern: #"&&#35;(\d{1,5});|&#(\d{1,6});"#) {
                let ns = next as NSString
                var output = ""
                var last = 0
                for match in regex.matches(in: next, range: NSRange(location: 0, length: ns.length)) {
                    output += ns.substring(with: NSRange(location: last, length: match.range.location - last))
                    // "&&#35;40;"는 "&#40;"의 "#"이 한 번 더 인코딩된 형태다. 뒤쪽 숫자가 실제 문자 코드다.
                    let group = match.range(at: 1).location != NSNotFound ? 1 : 2
                    if let code = Int(ns.substring(with: match.range(at: group))), let scalar = Unicode.Scalar(code) {
                        output.append(Character(scalar))
                    }
                    last = match.range.location + match.range.length
                }
                output += ns.substring(from: last)
                next = output
            }
            if next == result { break }
            result = next
        }
        return result
    }
}

private final class ItemXMLDelegate: NSObject, XMLParserDelegate {
    var items: [[String: String]] = []
    private var current: [String: String]?
    private var element = ""
    private var buffer = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "item" { current = [:] }
        element = elementName
        buffer = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "item" {
            if let current { items.append(current) }
            current = nil
        } else if current != nil {
            current?[elementName] = OpenDataClient.decodeEntities(buffer.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        buffer = ""
    }
}
