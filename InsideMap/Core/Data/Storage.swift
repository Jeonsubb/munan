import Foundation
import SwiftData

/// API 응답 캐시. 키 하나에 최신 응답 하나만 둔다.
@Model
final class CachedPayload {
    @Attribute(.unique) var key: String
    var data: Data
    var fetchedAt: Date

    init(key: String, data: Data, fetchedAt: Date) {
        self.key = key
        self.data = data
        self.fetchedAt = fetchedAt
    }
}

/// 즐겨찾는 좌석 구역.
@Model
final class FavoriteZone {
    var venueID: String
    var zoneID: String
    var addedAt: Date

    init(venueID: String, zoneID: String, addedAt: Date = .now) {
        self.venueID = venueID
        self.zoneID = zoneID
        self.addedAt = addedAt
    }
}

/// 사용자가 "예매함"으로 표시한 공연. 당일 알림과 위젯에 쓴다.
@Model
final class BookedPerformance {
    @Attribute(.unique) var performanceID: String
    var title: String
    var venueID: String?
    var venueText: String?
    var date: Date?
    var addedAt: Date

    init(performanceID: String, title: String, venueID: String?, venueText: String?, date: Date?, addedAt: Date = .now) {
        self.performanceID = performanceID
        self.title = title
        self.venueID = venueID
        self.venueText = venueText
        self.date = date
        self.addedAt = addedAt
    }
}

/// 기기 내에 저장하는 사용자 제보(CloudKit을 쓸 수 없을 때의 대체 저장소).
@Model
final class LocalReport {
    @Attribute(.unique) var id: String
    var venueID: String
    var placeID: String?
    var categoryRaw: String
    var text: String
    @Attribute(.externalStorage) var photo: Data?
    var createdAt: Date
    var confirmations: Int
    var confirmedByMe: Bool
    var isMine: Bool

    init(id: String, venueID: String, placeID: String?, categoryRaw: String, text: String, photo: Data?,
         createdAt: Date, confirmations: Int, confirmedByMe: Bool, isMine: Bool) {
        self.id = id
        self.venueID = venueID
        self.placeID = placeID
        self.categoryRaw = categoryRaw
        self.text = text
        self.photo = photo
        self.createdAt = createdAt
        self.confirmations = confirmations
        self.confirmedByMe = confirmedByMe
        self.isMine = isMine
    }
}

enum AppStorageSchema {
    static let models: [any PersistentModel.Type] = [CachedPayload.self, FavoriteZone.self, BookedPerformance.self, LocalReport.self]

    @MainActor
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema(models)
        if !inMemory {
            // App Group 권한이 있으면 SwiftData가 기본 저장 위치를 공유 컨테이너로 잡는다.
            // 캐시와 개인 설정은 앱 전용 영역에 두어야 하므로 저장 위치를 직접 지정한다.
            let directory = URL.applicationSupportDirectory
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let configuration = ModelConfiguration("InsideMap", schema: schema, url: directory.appending(path: "InsideMap.store"),
                                                   allowsSave: true, cloudKitDatabase: .none)
            if let container = try? ModelContainer(for: schema, configurations: [configuration]) { return container }
        }
        // 저장소를 열 수 없으면(스키마 변경 등) 메모리 저장소로 대체해 앱이 멈추지 않게 한다.
        let fallback = ModelConfiguration("InsideMapMemory", schema: schema, isStoredInMemoryOnly: true, allowsSave: true,
                                          groupContainer: .none, cloudKitDatabase: .none)
        // swiftlint:disable:next force_try
        return try! ModelContainer(for: schema, configurations: [fallback])
    }
}

/// SwiftData 위에 얹은 단순 키-값 캐시.
@MainActor
final class CacheStore {
    private let context: ModelContext

    init(container: ModelContainer) {
        context = ModelContext(container)
    }

    func read(_ key: String) -> (data: Data, fetchedAt: Date)? {
        var descriptor = FetchDescriptor<CachedPayload>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        guard let hit = try? context.fetch(descriptor).first else { return nil }
        return (hit.data, hit.fetchedAt)
    }

    func write(_ key: String, data: Data, fetchedAt: Date = .now) {
        var descriptor = FetchDescriptor<CachedPayload>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let hit = try? context.fetch(descriptor).first {
            hit.data = data
            hit.fetchedAt = fetchedAt
        } else {
            context.insert(CachedPayload(key: key, data: data, fetchedAt: fetchedAt))
        }
        try? context.save()
    }

    func readValue<T: Decodable>(_ key: String, as type: T.Type) -> (value: T, fetchedAt: Date)? {
        guard let hit = read(key), let value = try? JSONDecoder.app.decode(T.self, from: hit.data) else { return nil }
        return (value, hit.fetchedAt)
    }

    func writeValue<T: Encodable>(_ key: String, value: T, fetchedAt: Date = .now) {
        guard let data = try? JSONEncoder.app.encode(value) else { return }
        write(key, data: data, fetchedAt: fetchedAt)
    }
}

extension JSONDecoder {
    static var app: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

extension JSONEncoder {
    static var app: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

enum BundleData {
    static func data(named name: String, ext: String = "json", bundle: Bundle = .main) -> Data? {
        guard let url = bundle.url(forResource: name, withExtension: ext) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, named name: String, bundle: Bundle = .main) -> T? {
        guard let data = data(named: name, bundle: bundle) else { return nil }
        return try? JSONDecoder.app.decode(T.self, from: data)
    }
}
