import Foundation

/// "AI에게 묻기"가 다루는 질문 주제.
enum AskTopic: String, CaseIterable, Sendable, Identifiable {
    case sightline, route, restroom, elevator, nursingRoom, wheelchairRental, strollerStorage
    case parking, arrivalTime, evacuation, seats

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .sightline: return "좌석 시야"
        case .route: return "좌석까지 가는 길"
        case .restroom: return "화장실"
        case .elevator: return "엘리베이터"
        case .nursingRoom: return "수유실"
        case .wheelchairRental: return "휠체어 대여"
        case .strollerStorage: return "유아차 보관"
        case .parking: return "주차"
        case .arrivalTime: return "도착 시각"
        case .evacuation: return "비상 대피"
        case .seats: return "휠체어석"
        }
    }

    var symbolName: String {
        switch self {
        case .sightline: return "eye"
        case .route: return "point.topleft.down.to.point.bottomright.curvepath"
        case .restroom: return "toilet"
        case .elevator: return "arrow.up.arrow.down.square"
        case .nursingRoom: return "figure.and.child.holdinghands"
        case .wheelchairRental: return "figure.roll"
        case .strollerStorage: return "stroller"
        case .parking: return "parkingsign.circle"
        case .arrivalTime: return "clock"
        case .evacuation: return "figure.walk.departure"
        case .seats: return "chair"
        }
    }
}

/// 앱이 가진 데이터에서 만든 사실 한 문장. "AI에게 묻기"의 답은 이 문장을 그대로 보여 준다(AI가 문장을 만들지 않는다).
struct VenueFact: Identifiable, Hashable, Sendable {
    var id: String
    var topic: AskTopic
    var text: String
    /// 공식 자료로 확인되지 않아 현장 확인이 필요한 내용인지
    var needsCheck: Bool
    /// 자세한 내용을 볼 수 있는 화면
    var route: VenueRoute?
}

/// 공연장 데이터에서 주제별 사실 문장을 만든다. 데이터에 없는 내용은 "확인하지 못했다"는 문장으로 만들고, 없는 시설을 없다고 단정하지 않는다.
@MainActor
enum VenueFactBuilder {
    struct Input {
        var venue: Venue
        var scene: SceneConfig?
        var park: Park
        var mobility: MobilityType
        var congestion: [CongestionRecord]
        var now: Date = Date()
    }

    static func facts(_ input: Input) -> [VenueFact] {
        sightline(input) + route(input) + restroom(input) + elevator(input)
            + simpleFacility(input, kind: .nursingRoom, topic: .nursingRoom)
            + wheelchairRental(input)
            + simpleFacility(input, kind: .strollerStorage, topic: .strollerStorage)
            + parking(input) + arrival(input) + evacuation(input) + seats(input)
    }

    // MARK: 좌석 시야

    private static func sightline(_ input: Input) -> [VenueFact] {
        let venue = input.venue
        guard let scene = input.scene, let preset = scene.stage,
              let viewpoint = scene.viewpoints.first(where: \.isWheelchair) ?? scene.viewpoints.first else {
            return [VenueFact(id: "sightline.none", topic: .sightline,
                              text: String(localized: "이 공연장은 3D 좌석 시야 데이터가 없습니다."), needsCheck: true, route: .seatView(venue.id))]
        }
        let stage = PlannerObject.stage(from: preset).stageTarget
        let floor = viewpoint.floorPoint
        let eye = SightlineCalculator.eye(atFloor: floor)
        var frontRow = FrontRowConfig()
        if let distance = viewpoint.frontRowDistanceM { frontRow.distance = distance }
        if let drop = viewpoint.frontRowDropM { frontRow.drop = drop }
        let seated = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [])
        let wall = SightlineCalculator.standingAudience(viewerFloor: floor, stageCenter: stage.floorCenter, config: frontRow)
        let standing = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [wall])
        var result = [VenueFact(id: "sightline.ratio", topic: .sightline,
                                text: String(localized: "\(viewpoint.name.text()) 기준, 눈높이 1.2m에서 무대가 약 \(seated.roundedPercent)% 보입니다. 앞줄 관객이 일어서면 약 \(standing.roundedPercent)% 보입니다."),
                                needsCheck: !viewpoint.verified, route: .seatView(venue.id))]
        if !viewpoint.isWheelchair {
            result.append(VenueFact(id: "sightline.reference", topic: .sightline,
                                    text: String(localized: "이 공연장은 휠체어석 위치가 공개되어 있지 않아, 위 값은 참고 위치에서 계산한 것입니다."), needsCheck: true, route: nil))
        }
        if !preset.verified {
            result.append(VenueFact(id: "sightline.stage", topic: .sightline,
                                    text: String(localized: "무대 위치와 크기는 공연마다 달라서 가정값으로 계산했습니다. 공연장 구조물에 의한 가림은 3D 좌석 시야 화면에서 확인할 수 있습니다."),
                                    needsCheck: true, route: nil))
        }
        return result
    }

    // MARK: 좌석까지 가는 길

    static func preferredZone(_ venue: Venue) -> SeatZone? {
        venue.seatZones.first { $0.id.hasPrefix("wc") } ?? venue.seatZones.first
    }

    private static func route(_ input: Input) -> [VenueFact] {
        let venue = input.venue
        guard !venue.links.isEmpty, let zone = preferredZone(venue) else {
            return [VenueFact(id: "route.none", topic: .route,
                              text: String(localized: "이 공연장은 공개된 평면도가 없어 실내 동선을 안내하지 못합니다."), needsCheck: true, route: .route(venue.id))]
        }
        let gates = venue.places.filter { $0.kind == .gate }.map(\.id)
        let options = RoutePlanner.options(for: venue, scene: input.scene)
        guard let plan = RoutePlanner.best(venue: venue, fromAnyOf: gates, to: zone.placeId, mobility: input.mobility, options: options) else {
            return [VenueFact(id: "route.blocked", topic: .route,
                              text: String(localized: "\(String(localized: input.mobility.title)) 기준으로 \(zone.name.text())까지 계단 없이 가는 경로를 데이터에서 찾지 못했습니다. 공연장에 문의해 주세요."),
                              needsCheck: true, route: .route(venue.id))]
        }
        var result: [VenueFact] = []
        var summary = String(localized: "\(zone.name.text())까지는 \(plan.start.name.text())에서 들어가는 경로를 추천합니다. \(plan.steps.count)단계입니다.")
        if let distance = plan.totalDistanceM { summary += " " + String(localized: "거리는 \(RouteFormat.distance(distance))입니다.") }
        if let seconds = plan.totalSeconds { summary += " " + String(localized: "\(String(localized: input.mobility.title)) 기준 추정 소요 시간은 \(RouteFormat.duration(seconds))입니다.") }
        result.append(VenueFact(id: "route.summary", topic: .route, text: summary, needsCheck: !plan.isFullyVerifiedStepFree, route: .route(venue.id)))
        if plan.containsStairs {
            result.append(VenueFact(id: "route.stairs", topic: .route, text: String(localized: "이 경로에는 계단 구간이 있습니다."), needsCheck: false, route: nil))
        } else if plan.isFullyVerifiedStepFree {
            result.append(VenueFact(id: "route.stepfree", topic: .route, text: String(localized: "이 경로는 모든 구간이 무계단으로 확인되었습니다."), needsCheck: false, route: nil))
        } else {
            result.append(VenueFact(id: "route.unverified", topic: .route,
                                    text: String(localized: "계단으로 확인된 구간은 없습니다. 다만 \(plan.unverifiedStepCount)개 단계는 공식 자료만으로 무계단 여부를 확인하지 못해 현장 확인이 필요합니다."),
                                    needsCheck: true, route: nil))
        }
        if plan.steps.contains(where: { $0.link.slopePercent == nil }) {
            result.append(VenueFact(id: "route.slope", topic: .route, text: String(localized: "경사와 문 폭은 공개된 자료가 없습니다."), needsCheck: true, route: nil))
        }
        return result
    }

    // MARK: 편의시설

    private static func placeList(_ places: [VenuePlace], venue: Venue) -> String {
        places.map { place in
            let floor = venue.floor(place.floor)?.name.text() ?? ""
            return floor.isEmpty ? place.name.text() : "\(floor) \(place.name.text())"
        }.joined(separator: ", ")
    }

    private static func restroom(_ input: Input) -> [VenueFact] {
        let venue = input.venue
        let accessible = venue.places.filter { $0.kind == .restroomAccessible }
        let general = venue.places.filter { $0.kind == .restroom }
        var result: [VenueFact] = []
        if accessible.isEmpty {
            result.append(VenueFact(id: "restroom.accessible.none", topic: .restroom,
                                    text: String(localized: "장애인 화장실 위치는 공식 평면도에서 확인하지 못했습니다. 없다는 뜻이 아니라 공개 자료에 표시가 없다는 뜻입니다. 공연장에 문의해 주세요."),
                                    needsCheck: true, route: .facilities(venue.id)))
        } else {
            result.append(VenueFact(id: "restroom.accessible", topic: .restroom,
                                    text: String(localized: "장애인 화장실은 \(accessible.count)곳이 확인됩니다: \(placeList(accessible, venue: venue))."),
                                    needsCheck: accessible.contains { !$0.verified }, route: .facilities(venue.id)))
        }
        if !general.isEmpty {
            result.append(VenueFact(id: "restroom.general", topic: .restroom,
                                    text: String(localized: "일반 화장실은 평면도에서 \(general.count)곳이 확인됩니다."),
                                    needsCheck: general.contains { !$0.verified }, route: nil))
        }
        return result
    }

    private static func elevator(_ input: Input) -> [VenueFact] {
        let venue = input.venue
        let elevators = venue.places.filter { $0.kind == .elevator }
        if elevators.isEmpty {
            return [VenueFact(id: "elevator.none", topic: .elevator,
                              text: String(localized: "엘리베이터 위치는 공식 평면도에서 확인하지 못했습니다. 없다는 뜻이 아니라 공개 자료에 표시가 없다는 뜻입니다. 공연장에 문의해 주세요."),
                              needsCheck: true, route: .facilities(venue.id))]
        }
        let allVerified = elevators.allSatisfy(\.verified)
        var text = String(localized: "평면도에서 엘리베이터로 보이는 곳은 \(elevators.count)곳입니다: \(placeList(elevators, venue: venue)).")
        if !allVerified {
            text += " " + String(localized: "도면에 엘리베이터라는 글자가 없어 기호로 추정한 위치가 포함되어 있습니다. 관람객이 쓸 수 있는지는 현장 확인이 필요합니다.")
        }
        return [VenueFact(id: "elevator.list", topic: .elevator, text: text, needsCheck: !allVerified, route: .facilities(venue.id))]
    }

    private static func simpleFacility(_ input: Input, kind: PlaceKind, topic: AskTopic) -> [VenueFact] {
        let venue = input.venue
        let places = venue.places.filter { $0.kind == kind }
        let name = String(localized: kind.title)
        if places.isEmpty {
            return [VenueFact(id: "\(topic.rawValue).none", topic: topic,
                              text: String(localized: "\(name) 위치는 공식 평면도에 표시되어 있지 않습니다. 없다는 뜻이 아니라 공개 자료에 표시가 없다는 뜻입니다. 방문 전에 공연장에 문의해 주세요."),
                              needsCheck: true, route: .facilities(venue.id))]
        }
        return [VenueFact(id: "\(topic.rawValue).list", topic: topic,
                          text: String(localized: "\(name): \(placeList(places, venue: venue))."),
                          needsCheck: places.contains { !$0.verified }, route: .facilities(venue.id))]
    }

    private static func wheelchairRental(_ input: Input) -> [VenueFact] {
        var result = simpleFacility(input, kind: .wheelchairRental, topic: .wheelchairRental)
        let rentals = (input.park.amenities ?? []).filter { $0.kind == "wheelchairRental" }
        if !rentals.isEmpty {
            let names = rentals.map { $0.name.text() }.joined(separator: ", ")
            result.append(VenueFact(id: "wheelchairRental.park", topic: .wheelchairRental,
                                    text: String(localized: "올림픽공원 공식 안내에는 공원 안내센터의 휠체어 대여가 적혀 있습니다: \(names). 대수와 이용 조건은 현장에서 확인해 주세요."),
                                    needsCheck: true, route: nil))
        }
        return result
    }

    // MARK: 주차와 도착 시각

    private static func parking(_ input: Input) -> [VenueFact] {
        let venue = input.venue
        let suggestions = ParkingAdvisor.rank(park: input.park, venueID: venue.id)
        guard let nearest = suggestions.first(where: \.isOfficialNearest) else {
            return [VenueFact(id: "parking.none", topic: .parking,
                              text: String(localized: "공식 주차 안내에 이 공연장과 가장 가까운 주차장이 적혀 있지 않습니다. 주차 화면에서 실시간 주차 대수를 확인해 주세요."),
                              needsCheck: true, route: .parking(venue.id))]
        }
        var text = String(localized: "공식 주차 안내 기준으로 가장 가까운 주차장은 \(nearest.lot.name.text())입니다.")
        if let gate = input.park.points.first(where: { $0.id == nearest.lot.gate })?.name.text() {
            text += " " + String(localized: "차량 진입은 \(gate)입니다.")
        }
        return [VenueFact(id: "parking.nearest", topic: .parking, text: text, needsCheck: !nearest.lot.verified, route: .parking(venue.id)),
                VenueFact(id: "parking.accessible", topic: .parking,
                          text: String(localized: "장애인 주차면 수와 위치는 공개 데이터에 없습니다. 실시간 주차 대수는 주차 화면에서 볼 수 있습니다."),
                          needsCheck: true, route: nil)]
    }

    private static func arrival(_ input: Input) -> [VenueFact] {
        let weekday = Calendar.seoul.component(.weekday, from: input.now)
        let name = ParkingView.weekdayName(weekday)
        if let hour = CongestionAnalysis.recommendedArrivalHour(input.congestion, weekday: weekday) {
            return [VenueFact(id: "arrival.hour", topic: .arrivalTime,
                              text: String(localized: "주차장 혼잡도 기록을 보면 \(name)에는 \(hour + 1)시부터 혼잡 이상이 절반을 넘습니다. 차로 온다면 \(hour)시 이전 도착을 추천합니다. 다른 요일은 주차 화면에서 볼 수 있습니다."),
                              needsCheck: false, route: .parking(input.venue.id))]
        }
        return [VenueFact(id: "arrival.none", topic: .arrivalTime,
                          text: String(localized: "\(name)은 주차장 혼잡도 기록이 적어 추천 도착 시각을 계산하지 못했습니다. 다른 요일의 경향은 주차 화면에서 볼 수 있습니다."),
                          needsCheck: true, route: .parking(input.venue.id))]
    }

    // MARK: 대피와 좌석

    private static func evacuation(_ input: Input) -> [VenueFact] {
        let venue = input.venue
        let zone = preferredZone(venue)
        let routes = venue.evacuation.filter { $0.zoneId == zone?.id }
        var result: [VenueFact] = []
        if routes.isEmpty {
            result.append(VenueFact(id: "evacuation.none", topic: .evacuation,
                                    text: String(localized: "이 공연장은 공개된 자료로 대피 경로를 확인하지 못했습니다. 입장할 때 안내 요원에게 가장 가까운 무계단 대피로를 물어 두세요."),
                                    needsCheck: true, route: .evacuation(venue.id)))
        } else {
            let exits = routes.compactMap { venue.place($0.exitPlaceId)?.name.text() }
            let confirmed = routes.filter { $0.stepFree == true && $0.verified }.count
            var text = String(localized: "\(zone?.name.text() ?? "") 기준으로 평면도에서 읽은 대피 방향은 \(routes.count)개입니다: \(Array(Set(exits)).sorted().joined(separator: ", ")).")
            if confirmed == 0 {
                text += " " + String(localized: "이 가운데 무계단으로 확인된 경로는 없어 현장 확인이 필요합니다.")
            } else {
                text += " " + String(localized: "이 가운데 \(confirmed)개가 무계단으로 확인되었습니다.")
            }
            result.append(VenueFact(id: "evacuation.routes", topic: .evacuation, text: text, needsCheck: confirmed == 0, route: .evacuation(venue.id)))
        }
        result.append(VenueFact(id: "evacuation.staff", topic: .evacuation,
                                text: String(localized: "실제 비상 상황에서는 이 앱보다 안내 요원과 유도등을 먼저 따르세요. 비상시에는 엘리베이터를 쓸 수 없는 경우가 많습니다."),
                                needsCheck: false, route: nil))
        return result
    }

    private static func seats(_ input: Input) -> [VenueFact] {
        let venue = input.venue
        let wheelchair = venue.seatZones.filter { $0.id.hasPrefix("wc") }
        if wheelchair.isEmpty {
            return [VenueFact(id: "seats.none", topic: .seats,
                              text: String(localized: "이 공연장의 공식 자료에는 휠체어석 위치가 표시되어 있지 않습니다. 예매처나 공연장에 문의해 주세요."),
                              needsCheck: true, route: .route(venue.id))]
        }
        return wheelchair.map { zone in
            var text = String(localized: "휠체어석 구역: \(zone.name.text()).")
            if let capacity = zone.capacity { text += " " + String(localized: "공식 자료에 적힌 좌석 수는 \(capacity)석입니다.") }
            if let note = zone.capacityNote?.text(), !note.isEmpty { text += " " + note }
            return VenueFact(id: "seats.\(zone.id)", topic: .seats, text: text, needsCheck: !zone.verified, route: .route(venue.id))
        }
    }
}
