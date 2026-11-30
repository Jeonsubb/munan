import SwiftUI

/// 편의시설의 층별 위치와 검색.
struct FacilitiesScreen: View {
    var venue: Venue
    @State private var query = ""
    @State private var floorID: String?
    @State private var kindFilter: PlaceKind?
    @State private var selectedPlaceID: String?

    private var facilityPlaces: [VenuePlace] {
        venue.places.filter { PlaceKind.facilityKinds.contains($0.kind) }
    }

    private var availableKinds: [PlaceKind] {
        PlaceKind.facilityKinds.filter { kind in facilityPlaces.contains { $0.kind == kind } }
    }

    /// 요청 대상 5종 가운데 이 공연장의 공식 자료에서 찾지 못한 종류.
    private var missingCoreKinds: [PlaceKind] {
        PlaceKind.coreAccessibilityKinds.filter { kind in !facilityPlaces.contains { $0.kind == kind } }
    }

    private var currentFloor: VenueFloor? {
        venue.floor(floorID) ?? venue.floors.first
    }

    private var filtered: [VenuePlace] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        return facilityPlaces.filter { place in
            if let kindFilter, place.kind != kindFilter { return false }
            if let floor = currentFloor, place.floor != floor.id { return false }
            guard !needle.isEmpty else { return true }
            let haystack = [place.name.ko, place.name.en, String(localized: place.kind.title), place.note?.ko ?? "", place.note?.en ?? ""]
                .joined(separator: " ").lowercased()
            return haystack.contains(needle)
        }
        .sorted { a, b in
            let ia = PlaceKind.facilityKinds.firstIndex(of: a.kind) ?? 99, ib = PlaceKind.facilityKinds.firstIndex(of: b.kind) ?? 99
            return ia == ib ? a.name.text() < b.name.text() : ia < ib
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !missingCoreKinds.isEmpty { missingNotice }
                floorPicker
                kindPicker
                if let floor = currentFloor {
                    PlanCanvas(imageName: floor.planImage, aspect: floor.planAspect ?? 1.4,
                               markers: markers(on: floor), summary: planSummary(floor: floor))
                    if let note = floor.note?.text(), !note.isEmpty {
                        Text(verbatim: note).font(.footnote).foregroundStyle(Color.subtleText)
                    }
                }
                list
                SourceList(venue: venue)
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("편의시설")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("시설 이름으로 검색"))
        .sensoryFeedback(.selection, trigger: selectedPlaceID)
        .onAppear { if floorID == nil { floorID = defaultFloorID } }
    }

    private var defaultFloorID: String? {
        // 접근성 관련 시설이 가장 많은 층을 먼저 보여 준다.
        let counts = Dictionary(grouping: facilityPlaces.filter { PlaceKind.coreAccessibilityKinds.contains($0.kind) }, by: { $0.floor ?? "" })
        return counts.max { $0.value.count < $1.value.count }?.key ?? venue.floors.first?.id
    }

    private var missingNotice: some View {
        SolidCard {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("공식 평면도에서 찾지 못한 시설").font(.headline)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StatusTone.warning.color)
                }
                Text(verbatim: missingCoreKinds.map { String(localized: $0.title) }.joined(separator: ", "))
                    .font(.body.weight(.semibold))
                Text("위 시설은 공개된 평면도에 표시되어 있지 않아 위치를 안내하지 않습니다. 방문 전에 공연장에 문의해 주세요.")
                    .font(.subheadline)
                    .foregroundStyle(Color.subtleText)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("facilities.missingNotice")
    }

    private var floorPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "층")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(venue.floors) { floor in
                        FilterChip(title: floor.name.text(), isSelected: currentFloor?.id == floor.id) {
                            floorID = floor.id
                            selectedPlaceID = nil
                        }
                        .accessibilityIdentifier("facilities.floor.\(floor.id)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var kindPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "시설 종류")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterChip(title: String(localized: "전체"), isSelected: kindFilter == nil) { kindFilter = nil }
                    ForEach(availableKinds, id: \.self) { kind in
                        FilterChip(title: String(localized: kind.title), isSelected: kindFilter == kind) { kindFilter = kind }
                            .accessibilityIdentifier("facilities.kind.\(kind.rawValue)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private var list: some View {
        SectionTitle(title: "시설 목록", subtitle: "항목을 누르면 평면도에서 위치를 강조합니다.")
        if filtered.isEmpty {
            EmptyNotice(systemImage: "magnifyingglass", title: "조건에 맞는 시설이 없습니다",
                        message: "다른 층이나 다른 종류를 선택해 보세요.")
        }
        ForEach(filtered) { place in
            Button {
                selectedPlaceID = selectedPlaceID == place.id ? nil : place.id
            } label: {
                FacilityRow(place: place, floorName: venue.floor(place.floor)?.name.text(), isSelected: selectedPlaceID == place.id)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selectedPlaceID == place.id ? .isSelected : [])
            .accessibilityIdentifier("facilities.row.\(place.id)")
        }
    }

    private func markers(on floor: VenueFloor) -> [PlanMarker] {
        filtered.compactMap { place in
            guard place.floor == floor.id, let point = place.plan else { return nil }
            return PlanMarker(id: place.id, point: point, symbol: place.kind.symbolName, label: place.name.text(),
                              tone: place.verified ? .ok : .warning, highlighted: place.id == selectedPlaceID)
        }
    }

    private func planSummary(floor: VenueFloor) -> String {
        let onFloor = filtered.filter { $0.floor == floor.id }
        let grouped = Dictionary(grouping: onFloor, by: \.kind)
        let parts = PlaceKind.facilityKinds.compactMap { kind -> String? in
            guard let count = grouped[kind]?.count, count > 0 else { return nil }
            return String(localized: "\(String(localized: kind.title)) \(count)곳")
        }
        if parts.isEmpty { return String(localized: "\(floor.name.text())에 표시할 시설이 없습니다.") }
        return String(localized: "\(floor.name.text())에 표시된 시설: \(parts.joined(separator: ", ")). 자세한 내용은 아래 목록과 같습니다.")
    }
}

private struct FacilityRow: View {
    var place: VenuePlace
    var floorName: String?
    var isSelected: Bool

    var body: some View {
        SolidCard(padding: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: place.kind.symbolName)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: place.name.text().isEmpty ? String(localized: place.kind.title) : place.name.text()).font(.headline)
                    Text("\(Text(place.kind.title)) · \(floorName ?? String(localized: "층 정보 없음"))")
                        .font(.subheadline)
                        .foregroundStyle(Color.subtleText)
                    if let note = place.note?.text(), !note.isEmpty {
                        Text(verbatim: note).font(.footnote).foregroundStyle(Color.subtleText)
                    }
                    VerificationBadge(verified: place.verified)
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "scope").font(.title3).foregroundStyle(.tint).accessibilityHidden(true)
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.accentColor, lineWidth: isSelected ? 2.5 : 0))
        .accessibilityElement(children: .combine)
        .accessibilityHint("평면도에서 이 시설의 위치를 강조합니다.")
    }
}
