import SwiftUI

/// 좌석 구역별 대피 경로. 모든 내용이 앱 번들에 들어 있어 네트워크 없이 열린다.
struct EvacuationScreen: View {
    @Environment(AppEnvironment.self) private var environment
    var venue: Venue
    @State private var zoneID: String?

    private var zones: [SeatZone] {
        let withRoutes = venue.seatZones.filter { zone in venue.evacuation.contains { $0.zoneId == zone.id } }
        return withRoutes.isEmpty ? venue.seatZones : withRoutes
    }

    private var zone: SeatZone? { zones.first { $0.id == zoneID } ?? zones.first { $0.id.hasPrefix("wc") } ?? zones.first }

    private var routes: [EvacuationRoute] {
        guard let zone else { return [] }
        return venue.evacuation.filter { $0.zoneId == zone.id }.sorted { a, b in
            // 무계단이 확인된 경로, 미확인 경로, 계단 경로 순으로 보여 준다.
            func rank(_ r: EvacuationRoute) -> Int { r.stepFree == true ? 0 : (r.stepFree == nil ? 1 : 2) }
            return rank(a) == rank(b) ? a.exitPlaceId < b.exitPlaceId : rank(a) < rank(b)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                caution
                if zones.count > 1 {
                    SolidCard {
                        PickerRow(title: "좌석 구역", systemImage: "figure.roll", value: zone?.name.text() ?? "", identifier: "evacuation.zonePicker") {
                            Picker("좌석 구역", selection: Binding(get: { zone?.id }, set: { zoneID = $0 })) {
                                ForEach(zones) { zone in
                                    Text(verbatim: zone.name.text()).tag(String?.some(zone.id))
                                }
                            }
                        }
                    }
                } else if let zone {
                    SectionTitle(title: "좌석 구역", subtitle: nil)
                    Text(verbatim: zone.name.text()).font(.headline)
                }

                if routes.isEmpty {
                    SolidCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label {
                                Text("대피 경로 데이터 없음").font(.headline)
                            } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StatusTone.warning.color) }
                            Text("입장할 때 안내 요원에게 무계단 대피로를 물어 두세요.").font(.subheadline)
                        }
                    }
                    .accessibilityIdentifier("evacuation.empty")
                }

                ForEach(Array(routes.enumerated()), id: \.element.id) { index, route in
                    EvacuationCard(order: index + 1, route: route, venue: venue)
                        .accessibilityIdentifier("evacuation.route.\(index + 1)")
                }
                SourceList(venue: venue)
            }
            .padding(20)
        }
        .background(AppBackground())
        .navigationTitle("비상 대피")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var caution: some View {
        SolidCard {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text("비상시엔 안내 요원 먼저").font(.headline)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StatusTone.danger.color)
                    }
                    InfoBadge(kind: .verified, title: "오프라인 열람 가능")
                }
                Spacer(minLength: 0)
                InfoButton(title: "대피 안내를 읽는 법", lines: [
                    String(localized: "아래 경로는 공개된 평면도에서 읽은 참고 정보입니다."),
                    String(localized: "무계단 여부가 확인되지 않은 경로에는 \"현장 확인 필요\"라고 표시했습니다."),
                    String(localized: "비상시에는 엘리베이터를 쓸 수 없는 경우가 많습니다."),
                ])
            }
        }
        .accessibilityIdentifier("evacuation.caution")
    }
}

private struct EvacuationCard: View {
    var order: Int
    var route: EvacuationRoute
    var venue: Venue

    private var places: [VenuePlace] {
        let start = venue.seatZones.first { $0.id == route.zoneId }.flatMap { venue.place($0.placeId) }
        let middle = route.via.compactMap { venue.place($0) }
        let exit = venue.place(route.exitPlaceId)
        var all: [VenuePlace] = []
        for place in [start].compactMap({ $0 }) + middle + [exit].compactMap({ $0 }) where all.last?.id != place.id {
            all.append(place)
        }
        return all
    }

    private var floors: [String] {
        var seen: [String] = []
        for place in places { if let floor = place.floor, !seen.contains(floor) { seen.append(floor) } }
        return seen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SolidCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 8) {
                            Label {
                                Text("\(order). \(venue.place(route.exitPlaceId)?.name.text() ?? route.exitPlaceId)").font(.headline)
                            } icon: {
                                Image(systemName: "figure.walk.departure")
                            }
                            FlowLayout(spacing: 8) {
                                badges
                            }
                        }
                        Spacer(minLength: 0)
                        if let note = route.note?.text(), !note.isEmpty { InfoButton(title: "이 경로의 근거", lines: [note]) }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(places.enumerated()), id: \.offset) { index, place in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(index + 1)").font(.subheadline.weight(.bold).monospacedDigit()).frame(minWidth: 24)
                                Image(systemName: place.kind.symbolName).frame(width: 22).accessibilityHidden(true)
                                Text(verbatim: place.name.text().isEmpty ? String(localized: place.kind.title) : place.name.text())
                                    .font(.body)
                                    .compactLines(1)
                            }
                        }
                    }
                }
            }
            ForEach(floors, id: \.self) { floorID in
                if let floor = venue.floor(floorID), floor.planImage != nil {
                    PlanCanvas(imageName: floor.planImage, aspect: floor.planAspect ?? 1.4,
                               markers: markers(floor: floorID), paths: paths(floor: floorID),
                               summary: String(localized: "\(floor.name.text()) 대피 경로: \(places.filter { $0.floor == floorID }.map { $0.name.text() }.joined(separator: ", ")) 순서입니다."))
                }
            }
        }
    }

    @ViewBuilder
    private var badges: some View {
        switch route.stepFree {
        case true?: InfoBadge(kind: .stepFree, title: "무계단")
        case false?: InfoBadge(kind: .stairs)
        default: InfoBadge(kind: .needsCheck, title: "무계단 미확인 · 현장 확인 필요")
        }
        if route.verified { InfoBadge(kind: .verified) }
    }

    private func markers(floor: String) -> [PlanMarker] {
        places.enumerated().compactMap { index, place in
            guard place.floor == floor, let point = place.plan else { return nil }
            return PlanMarker(id: "\(index)-\(place.id)", point: point, symbol: place.kind.symbolName, label: place.name.text(),
                              order: index + 1, highlighted: index == places.count - 1)
        }
    }

    private func paths(floor: String) -> [[PlanPoint]] {
        var result: [[PlanPoint]] = []
        var current: [PlanPoint] = []
        for place in places {
            if place.floor == floor, let point = place.plan { current.append(point) }
            else if !current.isEmpty { result.append(current); current = [] }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
