import Foundation

/// 경로의 한 단계(링크 하나).
struct RouteStep: Hashable, Sendable, Identifiable {
    var link: VenueLink
    var from: VenuePlace
    var to: VenuePlace
    /// 거리(미터). 공식 수치가 없고 평면도 축척으로도 추정할 수 없으면 nil.
    var distanceM: Double?
    /// true면 distanceM이 공식 수치가 아니라 평면도 축척으로 추정한 값이다.
    var distanceIsEstimated: Bool
    var seconds: Double?
    var warnings: [RouteWarning]

    var id: String { link.id + ":" + from.id }
}

enum RouteWarning: String, Hashable, Sendable {
    /// 무계단 여부를 공식 자료로 확인할 수 없는 구간
    case stepFreeUnknown
    /// 계단 구간
    case stairs
    /// 위치 또는 연결이 현장 확인되지 않은 구간
    case unverified
    /// 경사 정보 없음
    case slopeUnknown
    /// 문 폭 정보 없음
    case doorWidthUnknown
}

struct RoutePlan: Hashable, Sendable {
    var start: VenuePlace
    var end: VenuePlace
    var steps: [RouteStep]
    var mobility: MobilityType

    var containsStairs: Bool { steps.contains { $0.link.kind == .stairs || $0.link.stepFree == false } }
    var unverifiedStepCount: Int { steps.filter { !$0.link.verified || $0.link.stepFree == nil }.count }
    var isFullyVerifiedStepFree: Bool { steps.allSatisfy { $0.link.verified && $0.link.stepFree == true } }

    /// 모든 단계의 거리를 알 때만 합계를 돌려준다.
    var totalDistanceM: Double? {
        var sum = 0.0
        for step in steps {
            guard let d = step.distanceM else { return nil }
            sum += d
        }
        return sum
    }

    var totalSeconds: Double? {
        var sum = 0.0
        for step in steps {
            guard let s = step.seconds else { return nil }
            sum += s
        }
        return sum
    }

    var floorsVisited: [String] {
        var seen: [String] = []
        for place in [start] + steps.map(\.to) {
            if let floor = place.floor, !seen.contains(floor) { seen.append(floor) }
        }
        return seen
    }
}

enum RouteFailure: Error, Equatable, Sendable {
    case unknownPlace
    /// 이동 유형으로 갈 수 있는 경로가 데이터에 없음(계단만 있는 경우 포함)
    case noAccessiblePath
}

/// 공연장 JSON의 places와 links로 만든 그래프에서 이동 유형에 맞는 경로를 고른다. 순수 계산이며 UI와 무관하다.
enum RoutePlanner {
    /// 엘리베이터 대기와 탑승에 드는 시간(초). 가정값이다.
    static let assumedElevatorSeconds = 60.0

    struct Options: Sendable {
        /// 층별 평면도 가로 전체의 실제 길이(미터). 있으면 좌표 사이 거리를 미터로 추정한다.
        var planWidthMeters: [String: Double] = [:]
        var planAspect: [String: Double] = [:]
        init(planWidthMeters: [String: Double] = [:], planAspect: [String: Double] = [:]) {
            self.planWidthMeters = planWidthMeters
            self.planAspect = planAspect
        }
    }

    static func options(for venue: Venue, scene: SceneConfig?) -> Options {
        var aspect: [String: Double] = [:]
        for floor in venue.floors { if let a = floor.planAspect { aspect[floor.id] = a } }
        return Options(planWidthMeters: scene?.planWidthMeters ?? [:], planAspect: aspect)
    }

    static func plan(venue: Venue, from startID: String, to endID: String, mobility: MobilityType,
                     options: Options = Options()) -> Result<RoutePlan, RouteFailure> {
        guard let start = venue.place(startID), let end = venue.place(endID) else { return .failure(.unknownPlace) }
        if startID == endID { return .success(RoutePlan(start: start, end: end, steps: [], mobility: mobility)) }

        let places = Dictionary(uniqueKeysWithValues: venue.places.map { ($0.id, $0) })
        var adjacency: [String: [(link: VenueLink, other: String)]] = [:]
        for link in venue.links where places[link.from] != nil && places[link.to] != nil {
            adjacency[link.from, default: []].append((link, link.to))
            adjacency[link.to, default: []].append((link, link.from))
        }

        // 다익스트라. 장소 수가 수십 개 수준이므로 단순 배열 탐색으로 충분하다.
        var dist: [String: Double] = [startID: 0]
        var prev: [String: (link: VenueLink, from: String)] = [:]
        var visited: Set<String> = []
        while true {
            guard let current = dist.filter({ !visited.contains($0.key) }).min(by: { a, b in
                a.value == b.value ? a.key < b.key : a.value < b.value
            })?.key else { break }
            if current == endID { break }
            visited.insert(current)
            for (link, other) in adjacency[current] ?? [] where !visited.contains(other) {
                guard let cost = cost(of: link, places: places, mobility: mobility, options: options) else { continue }
                let candidate = (dist[current] ?? 0) + cost
                if candidate < (dist[other] ?? .infinity) {
                    dist[other] = candidate
                    prev[other] = (link, current)
                }
            }
        }
        guard dist[endID] != nil else { return .failure(.noAccessiblePath) }

        var chain: [(link: VenueLink, from: String, to: String)] = []
        var cursor = endID
        while cursor != startID {
            guard let step = prev[cursor] else { return .failure(.noAccessiblePath) }
            chain.append((step.link, step.from, cursor))
            cursor = step.from
        }
        let steps: [RouteStep] = chain.reversed().compactMap { item in
            guard let a = places[item.from], let b = places[item.to] else { return nil }
            let measured = distance(of: item.link, a: a, b: b, options: options)
            var seconds: Double?
            if item.link.kind == .elevator {
                seconds = assumedElevatorSeconds
            } else if let d = measured.value {
                seconds = d / mobility.assumedSpeedMetersPerSecond
            }
            return RouteStep(link: item.link, from: a, to: b, distanceM: measured.value,
                             distanceIsEstimated: measured.estimated, seconds: seconds,
                             warnings: warnings(for: item.link))
        }
        return .success(RoutePlan(start: start, end: end, steps: steps, mobility: mobility))
    }

    /// 여러 출발 후보(예: 모든 출입문) 가운데 목적지까지의 비용이 가장 낮은 경로를 고른다.
    /// 확인된 무계단 경로가 있으면 그 경로가 우선하도록 비용에 벌점이 반영되어 있다.
    static func best(venue: Venue, fromAnyOf startIDs: [String], to endID: String, mobility: MobilityType,
                     options: Options = Options()) -> RoutePlan? {
        var best: (plan: RoutePlan, cost: Double)?
        for id in startIDs {
            guard case .success(let plan) = self.plan(venue: venue, from: id, to: endID, mobility: mobility, options: options) else { continue }
            let places = Dictionary(uniqueKeysWithValues: venue.places.map { ($0.id, $0) })
            let total = plan.steps.reduce(0.0) { $0 + (cost(of: $1.link, places: places, mobility: mobility, options: options) ?? 0) }
            if best == nil || total < best!.cost || (total == best!.cost && id < best!.plan.start.id) {
                best = (plan, total)
            }
        }
        return best?.plan
    }

    // MARK: - 비용

    /// 링크를 지나는 비용. nil이면 해당 이동 유형으로는 지날 수 없다.
    static func cost(of link: VenueLink, places: [String: VenuePlace], mobility: MobilityType, options: Options) -> Double? {
        let isStairs = link.kind == .stairs || link.stepFree == false
        if isStairs && mobility.excludesStairs { return nil }
        guard let a = places[link.from], let b = places[link.to] else { return nil }
        var base = distance(of: link, a: a, b: b, options: options).value ?? relativeLength(a: a, b: b, options: options)
        if link.kind == .elevator { base = max(base, 30) }
        var multiplier = 1.0
        var penalty = 0.0
        if isStairs {                                          // 보행 보조: 다른 길이 없을 때만 쓰는 마지막 대안
            multiplier *= 10
            penalty = 300
        }
        if link.stepFree == nil { multiplier *= 1.6 }          // 무계단 여부 미확인 구간은 불리하게
        if !link.verified { multiplier *= 1.15 }
        if link.kind == .ramp && mobility == .manualWheelchair { multiplier *= 1.3 }
        return max(base, 1) * multiplier + penalty
    }

    static func distance(of link: VenueLink, a: VenuePlace, b: VenuePlace, options: Options) -> (value: Double?, estimated: Bool) {
        if let d = link.distanceM { return (d, false) }
        guard link.kind != .elevator, link.kind != .stairs,
              let floor = a.floor, floor == b.floor, let pa = a.plan, let pb = b.plan,
              let width = options.planWidthMeters[floor], let aspect = options.planAspect[floor], aspect > 0 else {
            return (nil, false)
        }
        let dx = (pa.x - pb.x) * width
        let dy = (pa.y - pb.y) * width / aspect
        return ((dx * dx + dy * dy).squareRoot(), true)
    }

    /// 실제 거리를 모를 때 경로 비교에만 쓰는 상대 길이(화면에 표시하지 않는다).
    private static func relativeLength(a: VenuePlace, b: VenuePlace, options: Options) -> Double {
        guard let pa = a.plan, let pb = b.plan, a.floor == b.floor else { return 40 }
        let aspect = a.floor.flatMap { options.planAspect[$0] } ?? 1
        let dx = pa.x - pb.x
        let dy = (pa.y - pb.y) / max(aspect, 0.01)
        return (dx * dx + dy * dy).squareRoot() * 150
    }

    static func warnings(for link: VenueLink) -> [RouteWarning] {
        var result: [RouteWarning] = []
        if link.kind == .stairs || link.stepFree == false { result.append(.stairs) }
        else if link.stepFree == nil { result.append(.stepFreeUnknown) }
        if !link.verified { result.append(.unverified) }
        if link.slopePercent == nil && link.kind != .elevator { result.append(.slopeUnknown) }
        if link.doorWidthCm == nil && (link.kind == .door || link.kind == .elevator) { result.append(.doorWidthUnknown) }
        return result
    }
}
