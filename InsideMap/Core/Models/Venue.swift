import Foundation

/// 앱이 표시하는 언어. 시스템의 앱별 언어 설정을 따른다.
enum AppLanguage: String, Sendable, CaseIterable {
    case ko, en

    static var current: AppLanguage {
        let preferred = Bundle.main.preferredLocalizations.first ?? "ko"
        return preferred.hasPrefix("en") ? .en : .ko
    }
}

/// 공연장 JSON에 들어 있는 한국어·영어 문구 쌍.
struct LocalizedText: Codable, Hashable, Sendable {
    var ko: String
    var en: String

    init(ko: String, en: String) {
        self.ko = ko
        self.en = en
    }

    func text(_ language: AppLanguage = .current) -> String {
        switch language {
        case .ko: return ko.isEmpty ? en : ko
        case .en: return en.isEmpty ? ko : en
        }
    }

    var isEmpty: Bool { ko.isEmpty && en.isEmpty }
}

struct SourceRef: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var url: String
    var retrieved: String
}

struct PlanPoint: Codable, Hashable, Sendable {
    var x: Double
    var y: Double
}

enum PlaceKind: String, Codable, Sendable, CaseIterable {
    case gate, emergencyExit, elevator, ramp, stairs, concourse, seatZone
    case restroomAccessible, restroom, nursingRoom, wheelchairRental, strollerStorage
    case infoDesk, firstAid, store

    /// 편의시설 화면에 노출하는 종류. 경로 분기점(concourse)과 좌석 구역은 제외한다.
    static let facilityKinds: [PlaceKind] = [
        .restroomAccessible, .elevator, .wheelchairRental, .nursingRoom, .strollerStorage,
        .restroom, .ramp, .infoDesk, .firstAid, .store, .gate, .emergencyExit, .stairs,
    ]

    /// 사용자가 요청한 5종(장애인 화장실, 엘리베이터, 휠체어 대여, 수유실, 유아차 보관).
    static let coreAccessibilityKinds: [PlaceKind] = [
        .restroomAccessible, .elevator, .wheelchairRental, .nursingRoom, .strollerStorage,
    ]
}

struct VenueFloor: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: LocalizedText
    var planImage: String?
    var planAspect: Double?
    var sourceId: String?
    var note: LocalizedText?
}

struct VenuePlace: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var kind: PlaceKind
    var floor: String?
    var name: LocalizedText
    var plan: PlanPoint?
    var verified: Bool
    var sourceId: String?
    var note: LocalizedText?
}

enum LinkKind: String, Codable, Sendable {
    case walk, door, elevator, ramp, stairs
}

struct VenueLink: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var from: String
    var to: String
    var kind: LinkKind
    var distanceM: Double?
    var slopePercent: Double?
    var doorWidthCm: Double?
    /// true: 무계단 근거 있음, false: 계단 있음, nil: 공식 자료로 확인할 수 없음
    var stepFree: Bool?
    var verified: Bool
    var sourceId: String?
    var note: LocalizedText?
}

struct SeatZone: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var placeId: String
    var name: LocalizedText
    var capacity: Int?
    var capacityNote: LocalizedText?
    var verified: Bool
    var sourceId: String?
}

struct EvacuationRoute: Codable, Hashable, Sendable, Identifiable {
    var zoneId: String
    var exitPlaceId: String
    var via: [String]
    var stepFree: Bool?
    var verified: Bool
    var sourceId: String?
    var note: LocalizedText?

    var id: String { zoneId + "→" + exitPlaceId }
}

struct Venue: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: LocalizedText
    var aliases: [String]
    var summary: LocalizedText?
    var sources: [SourceRef]
    var floors: [VenueFloor]
    var places: [VenuePlace]
    var links: [VenueLink]
    var seatZones: [SeatZone]
    var evacuation: [EvacuationRoute]

    func place(_ id: String) -> VenuePlace? { places.first { $0.id == id } }
    func floor(_ id: String?) -> VenueFloor? { floors.first { $0.id == id } }
    func source(_ id: String?) -> SourceRef? { sources.first { $0.id == id } }

    /// 공연 데이터의 장소 문자열이 이 공연장을 가리키는지 판정한다. 공백과 대소문자는 무시한다.
    func matches(venueText: String) -> Bool {
        let needle = Venue.normalize(venueText)
        guard !needle.isEmpty else { return false }
        return ([name.ko, name.en] + aliases).contains { alias in
            let candidate = Venue.normalize(alias)
            return !candidate.isEmpty && needle.contains(candidate)
        }
    }

    static func normalize(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
    }
}

// MARK: - 공원 단위 지점

enum ParkPointKind: String, Codable, Sendable {
    case subway, parkingGate, dropoff, busStop
}

struct ParkPoint: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var kind: ParkPointKind
    var name: LocalizedText
    var lat: Double?
    var lon: Double?
    var verified: Bool
    var sourceId: String?
    var note: LocalizedText?
}

struct ParkingLot: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: LocalizedText
    var gate: String?
    var lat: Double?
    var lon: Double?
    var accessibleSpaces: Int?
    var verified: Bool
    var sourceId: String?
    var note: LocalizedText?
}

struct ParkVenueLocation: Codable, Hashable, Sendable {
    var venueId: String
    var lat: Double?
    var lon: Double?
    var nearestLots: [String]
    var verified: Bool
    var sourceId: String?
    var note: LocalizedText?
}

/// 공원 단위 편의 서비스(예: 안내센터의 휠체어 대여).
struct ParkAmenity: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var kind: String
    var name: LocalizedText
    var lat: Double?
    var lon: Double?
    var verified: Bool
    var sourceId: String?
    var note: LocalizedText?
}

struct Park: Codable, Hashable, Sendable {
    var sources: [SourceRef]
    var points: [ParkPoint]
    var parkingLots: [ParkingLot]
    var venues: [ParkVenueLocation]
    var amenities: [ParkAmenity]?

    static let empty = Park(sources: [], points: [], parkingLots: [], venues: [], amenities: nil)

    func location(of venueId: String) -> ParkVenueLocation? { venues.first { $0.venueId == venueId } }
}

enum Geo {
    /// 두 좌표 사이의 직선거리(미터). 실내외 경로 길이가 아니라 직선거리라는 점을 화면에 함께 표기한다.
    static func distanceMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let radius = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return radius * 2 * atan2(sqrt(a), sqrt(1 - a))
    }
}
