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
            .background(Color(.systemGroupedBackground))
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
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: venue.name.text()).font(.title3.weight(.bold))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                }
                if let summary = venue.summary?.text(), !summary.isEmpty {
                    Text(verbatim: summary).font(.subheadline).foregroundStyle(.secondary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { badges }
                    VStack(alignment: .leading, spacing: 6) { badges }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("공연장 안내로 이동합니다.")
    }

    @ViewBuilder
    private var badges: some View {
        if scene?.modelFile != nil {
            InfoBadge(kind: .verified, title: "3D 시야 제공")
        } else {
            InfoBadge(kind: .needsCheck, title: "3D 준비 중")
        }
        if venue.floors.contains(where: { $0.planImage != nil }) {
            InfoBadge(kind: .verified, title: "평면도 동선 제공")
        }
    }
}

// MARK: - 공연장 허브

struct VenueHubView: View {
    @Environment(AppEnvironment.self) private var environment
    var venue: Venue

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let summary = venue.summary?.text(), !summary.isEmpty {
                    SolidCard { Text(verbatim: summary).font(.body) }
                }
                VenueFeatureGrid(venue: venue)
                SourceList(venue: venue)
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(Text(verbatim: venue.name.text()))
        .navigationBarTitleDisplayMode(.large)
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                NavigationLink(value: VenueRoute.route(venue.id)) {
                    Label("좌석까지 가는 길 보기", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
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

/// 공연장에서 확인할 수 있는 기능 목록.
struct VenueFeatureGrid: View {
    @Environment(AppEnvironment.self) private var environment
    var venue: Venue

    private struct Item: Identifiable {
        var id: String
        var title: LocalizedStringKey
        var subtitle: LocalizedStringKey
        var symbol: String
        var route: VenueRoute
    }

    private var items: [Item] {
        [
            Item(id: "seat", title: "3D 좌석 시야", subtitle: "휠체어석 눈높이에서 무대가 얼마나 보이는지", symbol: "eye", route: .seatView(venue.id)),
            Item(id: "route", title: "문 안쪽 동선", subtitle: "출입문에서 좌석 구역까지 단계별 안내", symbol: "point.topleft.down.to.point.bottomright.curvepath", route: .route(venue.id)),
            Item(id: "facilities", title: "편의시설", subtitle: "장애인 화장실, 엘리베이터, 수유실 위치", symbol: "toilet", route: .facilities(venue.id)),
            Item(id: "evacuation", title: "비상 대피", subtitle: "좌석 구역별 대피 경로, 오프라인 열람", symbol: "figure.walk.departure", route: .evacuation(venue.id)),
            Item(id: "parking", title: "주차", subtitle: "실시간 주차 현황과 혼잡 경향", symbol: "parkingsign.circle", route: .parking(venue.id)),
            Item(id: "reports", title: "사용자 제보", subtitle: "동선 장애물과 고장 신고", symbol: "exclamationmark.bubble", route: .reports(venue.id)),
            Item(id: "planner", title: "기획사 모드", subtitle: "무대 배치에 따른 휠체어석 시야 점수", symbol: "square.3.layers.3d", route: .planner(venue.id)),
        ]
    }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(items) { item in
                NavigationLink(value: item.route) {
                    SolidCard(padding: 14) {
                        HStack(spacing: 14) {
                            Image(systemName: item.symbol)
                                .font(.title2)
                                .foregroundStyle(.tint)
                                .frame(width: 44, height: 44)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.headline)
                                Text(item.subtitle).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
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
                            Text(verbatim: source.url).font(.caption).foregroundStyle(.secondary)
                            Text("확인일: \(source.retrieved)").font(.caption).foregroundStyle(.secondary)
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
