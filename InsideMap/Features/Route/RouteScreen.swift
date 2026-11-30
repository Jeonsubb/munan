import SwiftData
import SwiftUI

extension LinkKind {
    var title: LocalizedStringResource {
        switch self {
        case .walk: return "이동"
        case .door: return "출입문 통과"
        case .elevator: return "엘리베이터"
        case .ramp: return "경사로"
        case .stairs: return "계단"
        }
    }

    var symbolName: String {
        switch self {
        case .walk: return "arrow.forward"
        case .door: return "door.left.hand.open"
        case .elevator: return "arrow.up.arrow.down.square"
        case .ramp: return "road.lanes"
        case .stairs: return "figure.stairs"
        }
    }
}

enum RouteFormat {
    static func distance(_ meters: Double) -> String {
        let rounded = meters < 20 ? (meters).rounded() : (meters / 5).rounded() * 5
        return String(localized: "약 \(Int(rounded))m")
    }

    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return String(localized: "약 \(max(total, 5))초") }
        let minutes = Int((Double(total) / 60).rounded(.up))
        return String(localized: "약 \(minutes)분")
    }
}

struct RouteScreen: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var modelContext
    @Query private var favorites: [FavoriteZone]
    var venue: Venue
    @State private var originID: String?
    @State private var zoneID: String?
    @State private var gateID: String?

    private var scene: SceneConfig? { environment.venues.scene(for: venue.id) }
    private var park: Park { environment.venues.park }
    private var gates: [VenuePlace] { venue.places.filter { $0.kind == .gate } }
    private var zone: SeatZone? { venue.seatZones.first { $0.id == zoneID } ?? defaultZone }
    private var origin: ParkPoint? { park.points.first { $0.id == originID } }

    /// 즐겨찾는 구역, 휠체어석 구역, 첫 구역 순으로 기본값을 고른다.
    private var defaultZone: SeatZone? {
        if let favorite = favorites.first(where: { $0.venueID == venue.id }),
           let zone = venue.seatZones.first(where: { $0.id == favorite.zoneID }) { return zone }
        return venue.seatZones.first { $0.id.hasPrefix("wc") } ?? venue.seatZones.first
    }

    private var options: RoutePlanner.Options { RoutePlanner.options(for: venue, scene: scene) }

    private var plan: RoutePlan? {
        guard let zone else { return nil }
        if let gateID {
            if case .success(let plan) = RoutePlanner.plan(venue: venue, from: gateID, to: zone.placeId, mobility: environment.mobility, options: options) {
                return plan
            }
            return nil
        }
        return RoutePlanner.best(venue: venue, fromAnyOf: gates.map(\.id), to: zone.placeId, mobility: environment.mobility, options: options)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                selectors
                if venue.links.isEmpty {
                    SolidCard {
                        Label {
                            Text("이 공연장은 공개된 평면도가 없어 실내 동선을 안내하지 못합니다. 현장 안내를 이용해 주세요.").font(.subheadline)
                        } icon: { Image(systemName: "map").foregroundStyle(StatusTone.warning.color) }
                    }
                } else if let plan {
                    summaryCard(plan)
                    outdoorCard(plan)
                    steps(plan)
                    plans(plan)
                } else {
                    SolidCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label {
                                Text("선택한 이동 유형으로 갈 수 있는 경로를 데이터에서 찾지 못했습니다.").font(.headline)
                            } icon: { Image(systemName: "xmark.octagon.fill").foregroundStyle(StatusTone.danger.color) }
                            Text("계단만 확인되는 구간은 휠체어와 유아차 경로에서 제외합니다. 다른 출입문이나 좌석 구역을 선택하거나 공연장에 문의해 주세요.")
                                .font(.subheadline)
                        }
                    }
                    .accessibilityIdentifier("route.noPath")
                }
                SolidCard {
                    Label { Text(environment.mobility.guidance).font(.subheadline) } icon: {
                        Image(systemName: environment.mobility.symbolName).foregroundStyle(.tint)
                    }
                }
                SourceList(venue: venue)
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("문 안쪽 동선")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                NavigationLink(value: VenueRoute.seatView(venue.id)) {
                    Label("이 좌석에서 보이는 무대 확인", systemImage: "eye")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("route.toSeatView")
            }
        }
        .sensoryFeedback(.selection, trigger: zoneID)
        .sensoryFeedback(.selection, trigger: gateID)
    }

    // MARK: 선택

    private var selectors: some View {
        SolidCard {
            VStack(alignment: .leading, spacing: 4) {
                PickerRow(title: "출발지", systemImage: "location") {
                    Picker("출발지", selection: $originID) {
                        Text("선택 안 함").tag(String?.none)
                        ForEach(park.points) { point in
                            Text(verbatim: point.name.text()).tag(String?.some(point.id))
                        }
                    }
                    .accessibilityIdentifier("route.originPicker")
                }
                Divider()
                PickerRow(title: "출입문", systemImage: "door.left.hand.open") {
                    Picker("출입문", selection: $gateID) {
                        Text("가장 적합한 문 자동 선택").tag(String?.none)
                        ForEach(gates) { gate in
                            Text(verbatim: "\(venue.floor(gate.floor)?.name.text() ?? "") \(gate.name.text())").tag(String?.some(gate.id))
                        }
                    }
                    .accessibilityIdentifier("route.gatePicker")
                }
                Divider()
                PickerRow(title: "좌석 구역", systemImage: "figure.roll") {
                    Picker("좌석 구역", selection: Binding(get: { zone?.id }, set: { zoneID = $0 })) {
                        ForEach(venue.seatZones) { zone in
                            Text(verbatim: zone.name.text()).tag(String?.some(zone.id))
                        }
                    }
                    .accessibilityIdentifier("route.zonePicker")
                }
                if let zone {
                    Divider()
                    favoriteButton(zone)
                    if let note = zone.capacityNote?.text(), !note.isEmpty {
                        Text(verbatim: note).font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
                    }
                    if !zone.verified { InfoBadge(kind: .needsCheck).padding(.top, 4) }
                }
            }
        }
    }

    private func favoriteButton(_ zone: SeatZone) -> some View {
        let isFavorite = favorites.contains { $0.venueID == venue.id && $0.zoneID == zone.id }
        return Button {
            if let existing = favorites.first(where: { $0.venueID == venue.id && $0.zoneID == zone.id }) {
                modelContext.delete(existing)
            } else {
                modelContext.insert(FavoriteZone(venueID: venue.id, zoneID: zone.id))
            }
            try? modelContext.save()
        } label: {
            Label(isFavorite ? "즐겨찾는 좌석 구역에서 빼기" : "즐겨찾는 좌석 구역으로 저장",
                  systemImage: isFavorite ? "star.fill" : "star")
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .accessibilityIdentifier("route.favoriteButton")
        .sensoryFeedback(.success, trigger: isFavorite)
    }

    // MARK: 요약

    private func summaryCard(_ plan: RoutePlan) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "\(plan.start.name.text()) → \(plan.end.name.text())").font(.title3.weight(.bold))
                AdaptiveStack(spacing: 16) {
                    Label {
                        if let distance = plan.totalDistanceM { Text(verbatim: RouteFormat.distance(distance)) }
                        else { Text("거리 일부 미확인") }
                    } icon: { Image(systemName: "ruler") }
                    Label {
                        if let seconds = plan.totalSeconds { Text("\(RouteFormat.duration(seconds)) (추정)") }
                        else { Text("소요 시간 산정 불가") }
                    } icon: { Image(systemName: "clock") }
                    Label { Text("\(plan.steps.count)단계") } icon: { Image(systemName: "list.number") }
                }
                .font(.subheadline.weight(.semibold))
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { summaryBadges(plan) }
                    VStack(alignment: .leading, spacing: 6) { summaryBadges(plan) }
                }
                if plan.unverifiedStepCount > 0 {
                    Text("\(plan.unverifiedStepCount)개 단계는 공식 자료만으로 무계단 여부나 위치를 확인하지 못했습니다. 현장에서 확인해 주세요.")
                        .font(.subheadline)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("route.summary")
    }

    @ViewBuilder
    private func summaryBadges(_ plan: RoutePlan) -> some View {
        if plan.containsStairs { InfoBadge(kind: .stairs) }
        if plan.isFullyVerifiedStepFree { InfoBadge(kind: .stepFree, title: "무계단 확인") }
        else if !plan.containsStairs { InfoBadge(kind: .needsCheck, title: "무계단 여부 현장 확인 필요") }
        if plan.steps.contains(where: \.distanceIsEstimated) { InfoBadge(kind: .estimate, title: "거리는 평면도 기준 추정") }
    }

    @ViewBuilder
    private func outdoorCard(_ plan: RoutePlan) -> some View {
        if let origin {
            let location = park.location(of: venue.id)
            SolidCard {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(verbatim: "\(origin.name.text()) → \(venue.name.text()) \(plan.start.name.text())").font(.headline)
                    } icon: { Image(systemName: "figure.walk").foregroundStyle(.tint) }
                    if let oLat = origin.lat, let oLon = origin.lon, let vLat = location?.lat, let vLon = location?.lon {
                        let meters = Geo.distanceMeters(lat1: oLat, lon1: oLon, lat2: vLat, lon2: vLon)
                        Text("직선거리 \(RouteFormat.distance(meters)). 실제 보행로는 이보다 깁니다.").font(.subheadline)
                        Text("최소 \(RouteFormat.duration(meters / environment.mobility.assumedSpeedMetersPerSecond)) (추정)").font(.subheadline)
                    } else {
                        Text("좌표 데이터가 없어 야외 구간의 거리를 계산하지 못했습니다.").font(.subheadline)
                    }
                    Text("공원 안 야외 보행로의 경사와 턱 정보는 공개 데이터에 없습니다.").font(.footnote).foregroundStyle(.secondary)
                    if let note = origin.note?.text(), !note.isEmpty {
                        Text(verbatim: note).font(.footnote).foregroundStyle(.secondary)
                    }
                    InfoBadge(kind: .needsCheck)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: 단계

    @ViewBuilder
    private func steps(_ plan: RoutePlan) -> some View {
        SectionTitle(title: "단계별 안내")
        ForEach(Array(plan.steps.enumerated()), id: \.element.id) { index, step in
            RouteStepCard(order: index + 1, step: step, floorName: venue.floor(step.to.floor)?.name.text())
                .accessibilityIdentifier("route.step.\(index + 1)")
        }
    }

    // MARK: 평면도

    @ViewBuilder
    private func plans(_ plan: RoutePlan) -> some View {
        SectionTitle(title: "평면도 위 경로")
        ForEach(plan.floorsVisited, id: \.self) { floorID in
            if let floor = venue.floor(floorID) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: floor.name.text()).font(.headline)
                    PlanCanvas(imageName: floor.planImage, aspect: floor.planAspect ?? 1.4,
                               markers: markers(plan, floor: floorID), paths: paths(plan, floor: floorID),
                               summary: planSummary(plan, floor: floor))
                }
            }
        }
    }

    private func orderedPlaces(_ plan: RoutePlan) -> [VenuePlace] { [plan.start] + plan.steps.map(\.to) }

    private func markers(_ plan: RoutePlan, floor: String) -> [PlanMarker] {
        orderedPlaces(plan).enumerated().compactMap { index, place in
            guard place.floor == floor, let point = place.plan else { return nil }
            let isEnd = index == 0 || index == plan.steps.count
            return PlanMarker(id: "\(index)-\(place.id)", point: point, symbol: place.kind.symbolName, label: place.name.text(),
                              order: index + 1, highlighted: isEnd)
        }
    }

    private func paths(_ plan: RoutePlan, floor: String) -> [[PlanPoint]] {
        var result: [[PlanPoint]] = []
        var current: [PlanPoint] = []
        for place in orderedPlaces(plan) {
            if place.floor == floor, let point = place.plan {
                current.append(point)
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private func planSummary(_ plan: RoutePlan, floor: VenueFloor) -> String {
        let names = orderedPlaces(plan).filter { $0.floor == floor.id }.map { $0.name.text() }
        return String(localized: "\(floor.name.text()) 경로: \(names.joined(separator: ", ")) 순서로 이동합니다. 단계별 안내와 같은 내용입니다.")
    }
}

struct RouteStepCard: View {
    var order: Int
    var step: RouteStep
    var floorName: String?

    var body: some View {
        SolidCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Text("\(order)")
                        .font(.headline.monospacedDigit())
                        .frame(minWidth: 36, minHeight: 36)
                        .background(Color(.tertiarySystemFill), in: Circle())
                        .accessibilityLabel(Text("\(order)단계"))
                    VStack(alignment: .leading, spacing: 4) {
                        Label { Text(step.link.kind.title) } icon: { Image(systemName: step.link.kind.symbolName) }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(verbatim: "\(step.from.name.text()) → \(step.to.name.text())").font(.headline)
                        if let floorName { Text(verbatim: floorName).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                    row("거리", value: step.distanceM.map { RouteFormat.distance($0) + (step.distanceIsEstimated ? String(localized: " (평면도 기준 추정)") : "") })
                    row("경사", value: step.link.kind == .elevator ? String(localized: "해당 없음") : step.link.slopePercent.map { String(localized: "\(Int($0.rounded()))%") })
                    row("문 폭", value: step.link.doorWidthCm.map { String(localized: "\(Int($0.rounded()))cm") })
                    row("소요 시간", value: step.seconds.map { String(localized: "\(RouteFormat.duration($0)) (추정)") })
                }
                .font(.subheadline)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { badges }
                    VStack(alignment: .leading, spacing: 6) { badges }
                }
                if let note = step.link.note?.text(), !note.isEmpty {
                    Text(verbatim: note).font(.footnote).foregroundStyle(.secondary)
                }
                if let note = step.to.note?.text(), !note.isEmpty {
                    Text(verbatim: note).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: LocalizedStringKey, value: String?) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            if let value {
                Text(verbatim: value).fontWeight(.semibold)
            } else {
                Text("현장 확인 필요").fontWeight(.semibold)
            }
        }
    }

    @ViewBuilder
    private var badges: some View {
        if step.warnings.contains(.stairs) { InfoBadge(kind: .stairs) }
        else if step.link.stepFree == true { InfoBadge(kind: .stepFree) }
        else { InfoBadge(kind: .needsCheck, title: "무계단 여부 미확인") }
        if step.link.verified { InfoBadge(kind: .verified) } else { InfoBadge(kind: .needsCheck, title: "위치 현장 확인 필요") }
    }
}
