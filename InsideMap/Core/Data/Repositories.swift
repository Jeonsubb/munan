import Foundation

// MARK: - 프로토콜
// 모든 API는 이 프로토콜 뒤에 있다. 실패하거나 키가 없으면 구현체가 번들 샘플로 대체하고 origin을 .sample로 돌려준다.

@MainActor
protocol PerformanceRepository: AnyObject {
    func performances(language: AppLanguage, forceRefresh: Bool) async -> Loaded<[Performance]>
}

@MainActor
protocol ParkingRepository: AnyObject {
    func realtime(forceRefresh: Bool) async -> Loaded<ParkingRealtime>
    func congestion() async -> Loaded<[CongestionRecord]>
}

@MainActor
protocol VenueRepository: AnyObject {
    var venues: [Venue] { get }
    var park: Park { get }
    func scene(for venueID: String) -> SceneConfig?
}

// MARK: - 샘플 파일 형식

private struct SampleFile<Item: Decodable>: Decodable {
    struct Meta: Decodable {
        var dataset: String
        var identifier: String
        var fileDate: String?
    }
    var meta: Meta
    var items: [Item]
}

private struct PosterItem: Decodable {
    var id: String
    var title: String
    var dateText: String
    var venue: String
    var artist: String
    var imageURL: String
}

private struct EnglishItem: Decodable {
    var id: String
    var title: String
    var detailURL: String
    var imageURL: String
    var date: String
}

// MARK: - 공연장

@MainActor
final class BundleVenueRepository: VenueRepository {
    let venues: [Venue]
    let park: Park
    private let scenes: [String: SceneConfig]

    /// 번들에 들어 있는 `venue_*.json`을 모두 읽는다. 공연장을 추가하려면 JSON(과 3D 모델)만 넣으면 된다.
    init(bundle: Bundle = .main) {
        let urls = (bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
        var loaded: [Venue] = []
        var sceneTable: [String: SceneConfig] = [:]
        for url in urls {
            let name = url.deletingPathExtension().lastPathComponent
            guard let data = try? Data(contentsOf: url) else { continue }
            if name.hasPrefix("venue_") {
                do {
                    loaded.append(try JSONDecoder.app.decode(Venue.self, from: data))
                } catch {
                    assertionFailure("공연장 JSON 해석 실패 \(name): \(error)")
                }
            } else if name.hasPrefix("scene_"), let scene = try? JSONDecoder.app.decode(SceneConfig.self, from: data) {
                sceneTable[scene.venueId] = scene
            }
        }
        let order = ["kspo_dome", "sk_handball", "woori_art_hall", "lakeside_stage", "lawn_88"]
        venues = loaded.sorted { a, b in
            let ia = order.firstIndex(of: a.id) ?? order.count, ib = order.firstIndex(of: b.id) ?? order.count
            return ia == ib ? a.id < b.id : ia < ib
        }
        scenes = sceneTable
        park = BundleData.decode(Park.self, named: "park", bundle: bundle) ?? .empty
    }

    func scene(for venueID: String) -> SceneConfig? { scenes[venueID] }
}

// MARK: - 공연

@MainActor
final class DefaultPerformanceRepository: PerformanceRepository {
    private let config: AppConfig
    private let cache: CacheStore?
    private let client: OpenDataClient
    private let venues: [Venue]
    private let bundle: Bundle
    private var memory: [AppLanguage: Loaded<[Performance]>] = [:]

    // 공공데이터포털 Swagger 정의에서 확인한 최신 판의 uddi
    static let posterUddi = "uddi:60cae5a9-04d6-47b0-892a-d4e087b5820e"
    static let englishUddi = "uddi:529e34c7-352f-4d42-a863-b8ba2b7ab8e2"
    static let kcisaPerformancePath = "service/rest/meta/KSCperf"
    /// 공식 미리보기 응답에서 공연명이 아닌 예약 상태 값이 title에 들어 있는 것을 확인했다. 이런 항목은 목록에서 제외한다.
    static let placeholderTitles: Set<String> = ["예약완료", "준비대관", "예약대기", "대관불가"]

    init(config: AppConfig, cache: CacheStore?, venues: [Venue], client: OpenDataClient = OpenDataClient(), bundle: Bundle = .main) {
        self.config = config
        self.cache = cache
        self.venues = venues
        self.client = client
        self.bundle = bundle
    }

    /// 시험용: 이 id의 공연을 빼 두었다가, 풀어도 된다는 조건이 참이 된 뒤의 새로 고침부터 포함한다
    /// ("알림을 켠 뒤에 새 공연이 올라온 상황"을 실제 데이터로 재현).
    var holdBackUntilRefreshID: String?
    var canReleaseHoldBack: () -> Bool = { true }
    private var holdBackReleased = false

    func performances(language: AppLanguage, forceRefresh: Bool) async -> Loaded<[Performance]> {
        if !forceRefresh, let hit = memory[language] { return hit }
        var result = await load(language: language)
        if let id = holdBackUntilRefreshID, !holdBackReleased {
            if forceRefresh, canReleaseHoldBack() { holdBackReleased = true } else { result.value.removeAll { $0.id == id } }
        }
        memory[language] = result
        return result
    }

    private func load(language: AppLanguage) async -> Loaded<[Performance]> {
        let cacheKey = "performances.\(language.rawValue)"
        var reason: String?
        do {
            let live = try await fetchLive(language: language)
            cache?.writeValue(cacheKey, value: live.items)
            return Loaded(value: live.items, origin: .live, datasets: live.datasets, fetchedAt: .now)
        } catch OpenDataError.missingKey {
            reason = String(localized: "인증키가 설정되지 않았습니다.")
        } catch {
            reason = String(localized: "공연 데이터를 불러오지 못했습니다.")
        }
        if let cached = cache?.readValue(cacheKey, as: [Performance].self), !cached.value.isEmpty {
            return Loaded(value: cached.value, origin: .cache(cached.fetchedAt), datasets: datasets(for: language),
                          fetchedAt: cached.fetchedAt, fallbackReason: reason)
        }
        return Loaded(value: sample(language: language), origin: .sample, datasets: datasets(for: language),
                      fetchedAt: .now, fallbackReason: reason)
    }

    private func datasets(for language: AppLanguage) -> [DatasetInfo] {
        language == .en ? [.performanceEnglish] : [.performancePoster, .performanceEnglish]
    }

    private func fetchLive(language: AppLanguage) async throws -> (items: [Performance], datasets: [DatasetInfo]) {
        guard config.dataGoKrServiceKey != nil || config.kcisaServiceKey != nil else { throw OpenDataError.missingKey }
        var items: [Performance] = []
        var used: [DatasetInfo] = []
        var lastError: Error = OpenDataError.empty

        if config.dataGoKrServiceKey != nil {
            do {
                let rows = try await client.odcloudRows(identifier: DatasetInfo.performanceEnglish.identifier,
                                                        uddi: Self.englishUddi, serviceKey: config.dataGoKrServiceKey)
                let mapped = rows.compactMap { mapEnglish(row: $0) }
                if !mapped.isEmpty { items += mapped; used.append(.performanceEnglish) }
            } catch { lastError = error }
            if language == .ko {
                do {
                    let rows = try await client.odcloudRows(identifier: DatasetInfo.performancePoster.identifier,
                                                            uddi: Self.posterUddi, serviceKey: config.dataGoKrServiceKey)
                    let mapped = rows.compactMap { mapPoster(row: $0) }
                    if !mapped.isEmpty { items += mapped; used.append(.performancePoster) }
                } catch { lastError = error }
            }
        }
        if language == .ko, config.kcisaServiceKey != nil {
            do {
                let rows = try await client.kcisaItems(path: Self.kcisaPerformancePath, serviceKey: config.kcisaServiceKey)
                let mapped = rows.compactMap { mapKcisa(row: $0) }
                if !mapped.isEmpty { items += mapped; used.append(.performanceAPI) }
            } catch { lastError = error }
        }
        if items.isEmpty { throw lastError }
        return (Self.sorted(items), used)
    }

    // MARK: 변환

    func sample(language: AppLanguage) -> [Performance] {
        var items: [Performance] = []
        if let file = BundleData.decode(SampleFile<EnglishItem>.self, named: "sample_performances_en", bundle: bundle) {
            items += file.items.map { item in
                make(id: "en-" + item.id, title: item.title, dateText: item.date, venueText: nil, artist: nil,
                     image: item.imageURL, detail: item.detailURL, dataset: .performanceEnglish)
            }
        }
        if language == .ko, let file = BundleData.decode(SampleFile<PosterItem>.self, named: "sample_performances_ko", bundle: bundle) {
            items += file.items.map { item in
                make(id: item.id, title: item.title, dateText: item.dateText, venueText: item.venue, artist: item.artist,
                     image: item.imageURL, detail: nil, dataset: .performancePoster)
            }
        }
        return Self.sorted(items)
    }

    private func mapEnglish(row: [String: String]) -> Performance? {
        guard let title = row["공연제목"], !title.isEmpty else { return nil }
        let date = row["공연일자"] ?? row["등록일자"] ?? ""
        return make(id: "en-" + (row["일련번호"] ?? title), title: title, dateText: date, venueText: nil, artist: nil,
                    image: row["공연이미지"], detail: row["상세주소"], dataset: .performanceEnglish)
    }

    private func mapPoster(row: [String: String]) -> Performance? {
        guard let title = row["제목"], !title.isEmpty else { return nil }
        return make(id: "poster-" + (row["공연포스터 일련번호"] ?? row["일련번호"] ?? title), title: title,
                    dateText: row["공연일"] ?? "", venueText: row["공연장소"] ?? row["장소"], artist: row["공연가수"],
                    image: row["연결홈페이지주소"] ?? row["연결URL"], detail: nil, dataset: .performancePoster)
    }

    private func mapKcisa(row: [String: String]) -> Performance? {
        guard let title = row["title"]?.trimmingCharacters(in: .whitespaces), !title.isEmpty,
              !Self.placeholderTitles.contains(title) else { return nil }
        let date = (row["temporalCoverage"] ?? "").trimmingCharacters(in: .whitespaces)
        return make(id: "kcisa-" + (row["uci"] ?? title + date), title: title, dateText: date,
                    venueText: row["spatial"], artist: row["person"], image: row["referenceIdentifier"],
                    detail: row["url"], dataset: .performanceAPI)
    }

    private func make(id: String, title: String, dateText: String, venueText: String?, artist: String?,
                      image: String?, detail: String?, dataset: DatasetInfo) -> Performance {
        let range = PerformanceDateParser.range(in: dateText)
        let cleanVenue = venueText?.trimmingCharacters(in: .whitespaces)
        let venueSource = (cleanVenue?.isEmpty == false) ? cleanVenue! : title
        let venueID = venues.first { $0.matches(venueText: venueSource) }?.id
        return Performance(id: id, title: title.trimmingCharacters(in: .whitespaces), dateText: dateText,
                           startDate: range?.start, endDate: range?.end,
                           venueText: (cleanVenue?.isEmpty == false) ? cleanVenue : nil, venueID: venueID,
                           artist: (artist?.isEmpty == false) ? artist : nil,
                           imageURL: Self.url(image), detailURL: Self.url(detail), datasetID: dataset.identifier)
    }

    private static func url(_ text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), text.hasPrefix("http") else { return nil }
        if let url = URL(string: text) { return url }
        return text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
    }

    /// 날짜가 최근인 공연이 먼저 오도록 정렬한다. 날짜를 해석하지 못한 항목은 뒤로 보낸다.
    static func sorted(_ items: [Performance]) -> [Performance] {
        items.sorted { a, b in
            switch (a.startDate, b.startDate) {
            case let (x?, y?): return x == y ? a.id < b.id : x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.id < b.id
            }
        }
    }
}

// MARK: - 주차

@MainActor
final class DefaultParkingRepository: ParkingRepository {
    private let config: AppConfig
    private let cache: CacheStore?
    private let api: ParkingAPIClient
    private let openData: OpenDataClient
    private let bundle: Bundle
    private var congestionMemory: Loaded<[CongestionRecord]>?

    static let congestionUddi = "uddi:34862174-8dc7-4230-9d35-ea44801c18f1"
    /// 번들 샘플(sample_parking_realtime.json)을 실제 API에서 받아 둔 시각
    static let sampleCapturedAt = ISO8601DateFormatter().date(from: "2026-11-30T14:44:13Z") ?? .distantPast

    init(config: AppConfig, cache: CacheStore?, openData: OpenDataClient = OpenDataClient(), bundle: Bundle = .main,
         session: URLSession = .shared) {
        self.config = config
        self.cache = cache
        self.api = ParkingAPIClient(apiKey: config.parkingAPIKey, session: session)
        self.openData = openData
        self.bundle = bundle
    }

    func realtime(forceRefresh: Bool) async -> Loaded<ParkingRealtime> {
        var reason: String?
        do {
            let value = try await api.fetch()
            cache?.writeValue("parking.realtime", value: value, fetchedAt: value.fetchedAt)
            return Loaded(value: value, origin: .live, datasets: [.parkingRealtime], fetchedAt: value.fetchedAt)
        } catch ParkingAPIError.missingKey {
            reason = String(localized: "인증키가 설정되지 않았습니다.")
        } catch {
            reason = String(localized: "실시간 주차현황을 불러오지 못했습니다.")
        }
        if let cached = cache?.readValue("parking.realtime", as: ParkingRealtime.self) {
            return Loaded(value: cached.value, origin: .cache(cached.fetchedAt), datasets: [.parkingRealtime],
                          fetchedAt: cached.fetchedAt, fallbackReason: reason)
        }
        let count = BundleData.data(named: "sample_parking_realtime", bundle: bundle).flatMap(ParkingAPIClient.parseParkedCount) ?? 0
        return Loaded(value: ParkingRealtime(parkedCount: count, fetchedAt: Self.sampleCapturedAt), origin: .sample,
                      datasets: [.parkingRealtime], fetchedAt: Self.sampleCapturedAt, fallbackReason: reason)
    }

    func congestion() async -> Loaded<[CongestionRecord]> {
        if let congestionMemory { return congestionMemory }
        var reason: String?
        if config.dataGoKrServiceKey != nil {
            do {
                let rows = try await openData.odcloudRows(identifier: DatasetInfo.parkingCongestion.identifier,
                                                          uddi: Self.congestionUddi, serviceKey: config.dataGoKrServiceKey, perPage: 2000)
                let records = rows.compactMap(Self.record(from:))
                if !records.isEmpty {
                    cache?.writeValue("parking.congestion", value: records)
                    let loaded = Loaded(value: records, origin: .live, datasets: [.parkingCongestion], fetchedAt: Date.now)
                    congestionMemory = loaded
                    return loaded
                }
                reason = String(localized: "혼잡도 데이터를 해석하지 못했습니다.")
            } catch {
                reason = String(localized: "혼잡도 데이터를 불러오지 못했습니다.")
            }
        } else {
            reason = String(localized: "인증키가 설정되지 않았습니다.")
        }
        if let cached = cache?.readValue("parking.congestion", as: [CongestionRecord].self), !cached.value.isEmpty {
            return Loaded(value: cached.value, origin: .cache(cached.fetchedAt), datasets: [.parkingCongestion],
                          fetchedAt: cached.fetchedAt, fallbackReason: reason)
        }
        let records = BundleData.decode(SampleFile<CongestionRecord>.self, named: "sample_congestion", bundle: bundle)?.items ?? []
        let loaded = Loaded(value: records, origin: .sample, datasets: [.parkingCongestion], fetchedAt: Date.now, fallbackReason: reason)
        congestionMemory = loaded
        return loaded
    }

    static func record(from row: [String: String]) -> CongestionRecord? {
        guard let lot = row["주차구역"], let levelText = row["혼잡도"], let level = CongestionLevel(rawValue: levelText),
              let date = row["등록일"], let time = row["등록시간"], let hour = Int(time.prefix(2)) else { return nil }
        return CongestionRecord(seq: Int(row["일련번호"] ?? "") ?? 0, lotId: Int(row["주차장아이디"] ?? "") ?? 0,
                                lot: lot, level: level, date: date, hour: hour)
    }
}
