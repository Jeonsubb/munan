import SwiftUI
import WidgetKit

/// 공연장 단위 화면으로 가는 경로.
enum VenueRoute: Hashable {
    case hub(String)
    case seatView(String)
    case route(String)
    case facilities(String)
    case evacuation(String)
    case planner(String)
    case parking(String)
    case reports(String)
    case ask(String)

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .hub(let id): VenueResolver(venueID: id) { VenueHubView(venue: $0) }
        case .seatView(let id): VenueResolver(venueID: id) { SeatViewScreen(venue: $0) }
        case .route(let id): VenueResolver(venueID: id) { RouteScreen(venue: $0) }
        case .facilities(let id): VenueResolver(venueID: id) { FacilitiesScreen(venue: $0) }
        case .evacuation(let id): VenueResolver(venueID: id) { EvacuationScreen(venue: $0) }
        case .planner(let id): VenueResolver(venueID: id) { PlannerScreen(venue: $0) }
        case .parking(let id): ParkingView(targetVenueID: id)
        case .reports(let id): ReportListView(venueID: id)
        case .ask(let id): VenueResolver(venueID: id) { AskScreen(venue: $0) }
        }
    }
}

private struct VenueResolver<Content: View>: View {
    @Environment(AppEnvironment.self) private var environment
    var venueID: String
    @ViewBuilder var content: (Venue) -> Content

    var body: some View {
        if let venue = environment.venue(venueID) {
            content(venue)
        } else {
            EmptyNotice(systemImage: "building.columns", title: "공연장 정보를 찾을 수 없습니다", message: "공연장 목록에서 다시 선택해 주세요.")
        }
    }
}

enum WidgetRefresher {
    static func reload() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - 공연장 목록

struct VenueListView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(environment.venues.venues) { venue in
                        NavigationLink(value: VenueRoute.hub(venue.id)) {
                            VenueRow(venue: venue, scene: environment.venues.scene(for: venue.id))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("venues.row.\(venue.id)")
                    }
                    if environment.venues.venues.isEmpty {
                        EmptyNotice(systemImage: "building.columns", title: "공연장 데이터가 없습니다",
                                    message: "앱 번들에 공연장 JSON이 포함되어 있는지 확인해 주세요.")
                    }
                }
                .padding(20)
            }
            .background(AppBackground())
            .navigationTitle("공연장")
            .navigationDestination(for: VenueRoute.self) { $0.destination }
        }
    }
}

private struct VenueRow: View {
    var venue: Venue
    var scene: SceneConfig?

    var body: some View {
        GlassCard {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: venue.name.text()).font(.title3.weight(.bold))
                    HStack(spacing: 14) {
                        capability("eye", available: scene?.stage != nil && !(scene?.viewpoints.isEmpty ?? true), label: "3D 시야")
                        capability("point.topleft.down.to.point.bottomright.curvepath", available: !venue.links.isEmpty, label: "실내 동선")
                        capability("figure.roll", available: venue.seatZones.contains { $0.id.hasPrefix("wc") }, label: "휠체어석 위치")
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").foregroundStyle(Color.subtleText).accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("공연장 안내로 이동합니다.")
    }

    /// 제공 여부를 기호 모양(체크 또는 빗금)과 접근성 문구로 함께 전달한다.
    private func capability(_ symbol: String, available: Bool, label: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Image(systemName: available ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(available ? StatusTone.ok.color : Color.subtleText)
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(available ? "제공" : "자료 없음"))
    }
}

// MARK: - 공연장 허브

struct VenueHubView: View {
    @Environment(AppEnvironment.self) private var environment
    var venue: Venue

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VenueFeatureGrid(venue: venue)
                SourceList(venue: venue)
            }
            .padding(20)
        }
        .background(AppBackground())
        .navigationTitle(Text(verbatim: venue.name.text()))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if let summary = venue.summary?.text(), !summary.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { InfoButton(title: "공연장 소개", lines: [summary]) }
            }
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                NavigationLink(value: VenueRoute.route(venue.id)) {
                    Label("좌석까지 가는 길", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("hub.primaryRoute")
            }
        }
    }
}

/// 공연장에서 확인할 수 있는 기능. 큰 아이콘과 짧은 이름만 보여 준다.
struct VenueFeatureGrid: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var typeSize
    var venue: Venue

    private struct Item: Identifiable {
        var id: String
        var title: LocalizedStringKey
        var hint: LocalizedStringKey
        var symbol: String
        var route: VenueRoute

        /// 기능마다 다른 색. 흰 기호와의 대비가 4.5:1 이상인 짙은 색만 쓴다.
        var color: Color {
            switch id {
            case "seat": return Color(red: 0.04, green: 0.31, blue: 0.61)
            case "route": return Color(red: 0.04, green: 0.42, blue: 0.42)
            case "ask": return Color(red: 0.36, green: 0.25, blue: 0.66)
            case "facilities": return Color(red: 0.04, green: 0.42, blue: 0.18)
            case "evacuation": return Color(red: 0.63, green: 0.08, blue: 0.10)
            case "parking": return Color(red: 0.23, green: 0.25, blue: 0.62)
            case "reports": return Color(red: 0.60, green: 0.29, blue: 0.00)
            default: return Color(red: 0.24, green: 0.29, blue: 0.36)
            }
        }
    }

    private var items: [Item] {
        [
            Item(id: "seat", title: "좌석 시야", hint: "휠체어석 눈높이에서 무대가 얼마나 보이는지 3D로 봅니다.", symbol: "eye", route: .seatView(venue.id)),
            Item(id: "route", title: "가는 길", hint: "출입문에서 좌석 구역까지 단계별로 안내합니다.", symbol: "point.topleft.down.to.point.bottomright.curvepath", route: .route(venue.id)),
            Item(id: "ask", title: "AI에게 묻기", hint: "말하듯 물으면 확인된 정보만 골라서 답합니다.", symbol: "sparkles", route: .ask(venue.id)),
            Item(id: "facilities", title: "편의시설", hint: "장애인 화장실, 엘리베이터, 수유실 위치를 봅니다.", symbol: "toilet", route: .facilities(venue.id)),
            Item(id: "evacuation", title: "비상 대피", hint: "좌석 구역별 대피 경로를 봅니다. 오프라인에서도 열립니다.", symbol: "figure.walk.departure", route: .evacuation(venue.id)),
            Item(id: "parking", title: "주차", hint: "실시간 주차 현황과 혼잡 경향을 봅니다.", symbol: "parkingsign.circle", route: .parking(venue.id)),
            Item(id: "reports", title: "제보", hint: "동선 장애물과 고장을 신고하거나 확인합니다.", symbol: "exclamationmark.bubble", route: .reports(venue.id)),
            Item(id: "planner", title: "기획사 모드", hint: "무대 배치에 따른 휠체어석 시야 점수를 계산합니다.", symbol: "square.3.layers.3d", route: .planner(venue.id)),
        ]
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(items) { item in
                NavigationLink(value: item.route) {
                    SolidCard(padding: 14) {
                        VStack(spacing: 10) {
                            Image(systemName: item.symbol)
                                .font(.system(.title, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 62, height: 62)
                                .background(item.color.gradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .accessibilityHidden(true)
                            Text(item.title)
                                .font(.headline)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 96)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text(item.hint))
                .accessibilityIdentifier("feature.\(item.id)")
            }
        }
    }
}

/// 공연장 데이터의 출처 목록.
struct SourceList: View {
    var venue: Venue

    var body: some View {
        if !venue.sources.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(venue.sources) { source in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: source.title).font(.footnote.weight(.semibold))
                            Text(verbatim: source.url).font(.caption).foregroundStyle(Color.subtleText)
                            Text("확인일: \(source.retrieved)").font(.caption).foregroundStyle(Color.subtleText)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            } label: {
                Label("이 공연장 안내의 근거 자료", systemImage: "doc.text.magnifyingglass").font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
    }
}

/// 공식 자료 확인 여부를 알리는 배지.
struct VerificationBadge: View {
    var verified: Bool

    var body: some View {
        InfoBadge(kind: verified ? .verified : .needsCheck)
    }
}
