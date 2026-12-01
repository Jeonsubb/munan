import SwiftData
import SwiftUI

@MainActor
@Observable
final class HomeViewModel {
    var loaded: Loaded<[Performance]>?
    var isLoading = false
    var venueFilter: String?
    /// 화면 시험과 미리보기에서 "오늘"을 고정할 수 있게 주입한다.
    var now: () -> Date = { Date() }

    func load(using repository: any PerformanceRepository, force: Bool = false) async {
        isLoading = true
        loaded = await repository.performances(language: .current, forceRefresh: force)
        isLoading = false
    }

    /// 0이면 이번 주, -1이면 지난주
    var weekOffset = 0

    private var filtered: [Performance] {
        let all = loaded?.value ?? []
        guard let venueFilter else { return all }
        return all.filter { $0.venueID == venueFilter }
    }

    var today: [Performance] {
        let day = now()
        return filtered.filter { $0.isOngoing(on: day) }
    }

    /// 선택한 주의 월요일과 일요일
    var weekRange: (start: Date, end: Date) {
        let calendar = Calendar.seoul
        let base = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: now()) ?? now()
        let start = calendar.dateInterval(of: .weekOfYear, for: base)?.start ?? calendar.startOfDay(for: base)
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        return (start, end)
    }

    var week: [Performance] {
        let range = weekRange
        return filtered.filter { $0.overlaps(from: range.start, to: range.end) }
            .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
    }

    var weekTitle: String {
        let range = weekRange
        var format = Date.FormatStyle.dateTime.month(.abbreviated).day()
        format.timeZone = Calendar.seoul.timeZone
        return "\(range.start.formatted(format)) ~ \(range.end.formatted(format))"
    }

    /// 데이터에 공연이 들어 있는 주 가운데 오늘과 가장 가까운 주로 옮긴다.
    func jumpToNearestWeekWithData() {
        let calendar = Calendar.seoul
        let today = now()
        let candidates = filtered.compactMap(\.startDate)
        guard let nearest = candidates.min(by: { abs($0.timeIntervalSince(today)) < abs($1.timeIntervalSince(today)) }),
              let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let thatWeek = calendar.dateInterval(of: .weekOfYear, for: nearest)?.start else { return }
        weekOffset = calendar.dateComponents([.weekOfYear], from: thisWeek, to: thatWeek).weekOfYear ?? 0
    }

    var hasAnyDatedPerformance: Bool { filtered.contains { $0.startDate != nil } }
}

struct HomeView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = HomeViewModel()
    @State private var showMobility = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    mobilityCard
                    venueFilter
                    ticketAlertToggle
                    content
                    if let loaded = model.loaded {
                        DataSourceFooter(datasets: loaded.datasets, origin: loaded.origin, fetchedAt: loaded.fetchedAt,
                                         fallbackReason: loaded.fallbackReason)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(AppBackground())
            .navigationTitle("문 안쪽 지도")
            .navigationDestination(for: Performance.self) { PerformanceDetailView(performance: $0) }
            .navigationDestination(for: VenueRoute.self) { $0.destination }
            .refreshable { await reload(force: true) }
            .task { if model.loaded == nil { await reload(force: false) } }
            .onChange(of: scenePhase) { _, phase in
                // 앱으로 돌아올 때마다 공연 목록을 다시 받아 새 공연을 확인한다.
                if phase == .active, model.loaded != nil { Task { await reload(force: true) } }
            }
            .sheet(isPresented: $showMobility) { MobilityOnboardingView() }
        }
    }

    private var mobilityCard: some View {
        Button {
            showMobility = true
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                Text("예매 전에, 문 안쪽까지")
                    .font(.title2.weight(.bold))
                HStack(spacing: 12) {
                    Image(systemName: environment.mobility.symbolName)
                        .font(.title2)
                        .frame(width: 48, height: 48)
                        .background(Color.white.opacity(0.18), in: Circle())
                        .accessibilityHidden(true)
                    Text(environment.mobility.title).font(.headline)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.headline).accessibilityHidden(true)
                }
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.gradient, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: Color(red: 0.04, green: 0.18, blue: 0.42).opacity(0.3), radius: 14, y: 8)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("내 이동 유형"))
        .accessibilityValue(Text(environment.mobility.title))
        .accessibilityHint("이동 유형을 바꿉니다.")
        .accessibilityIdentifier("home.mobilityCard")
    }

    private func reload(force: Bool) async {
        await model.load(using: environment.performances, force: force)
        if environment.launch.initialTab == "homeWeek", model.weekOffset == 0, model.week.isEmpty { model.jumpToNearestWeekWithData() }
        await environment.tickets.check(model.loaded?.value ?? []) { environment.venue($0)?.name.text() }
    }

    /// 선택한 공연장에 새 공연이 올라오면 알림을 받는 스위치.
    @ViewBuilder
    private var ticketAlertToggle: some View {
        if let venueID = model.venueFilter {
            SolidCard(padding: 12) {
                Toggle(isOn: Binding(get: { environment.tickets.isFollowing(venueID) }, set: { on in
                    Task { await environment.tickets.setFollowing(venueID, on, current: model.loaded?.value ?? []) }
                })) {
                    Label("새 공연 알림", systemImage: "bell.badge")
                        .font(.headline)
                }
                .frame(minHeight: 44)
                .accessibilityHint("이 공연장에 새 공연이 올라오면 알려 드립니다.")
                .accessibilityIdentifier("home.ticketAlert")
            }
        }
    }

    private var venueFilter: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterChip(title: String(localized: "전체"), isSelected: model.venueFilter == nil) { model.venueFilter = nil }
                        .accessibilityIdentifier("home.filter.all")
                    ForEach(environment.venues.venues) { venue in
                        FilterChip(title: venue.name.text(), isSelected: model.venueFilter == venue.id) { model.venueFilter = venue.id }
                            .accessibilityIdentifier("home.filter.\(venue.id)")
                    }
                }
                .padding(.vertical, 2)
            }
            .sensoryFeedback(.selection, trigger: model.venueFilter)
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.loaded == nil {
            ProgressView("공연 정보를 불러오는 중입니다.")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else {
            if model.weekOffset == 0 {
                if !model.today.isEmpty {
                    section(title: "오늘 공연", items: model.today)
                }
            }
            weekSection
        }
    }

    private var weekSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: model.weekOffset == 0 ? "이번 주 공연" : "주간 공연")
            SolidCard(padding: 8) {
                HStack(spacing: 4) {
                    Button { model.weekOffset -= 1 } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("이전 주"))
                    .accessibilityIdentifier("home.week.previous")
                    Text(verbatim: model.weekTitle)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("home.week.title")
                    Button { model.weekOffset += 1 } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("다음 주"))
                    .accessibilityIdentifier("home.week.next")
                }
            }
            .sensoryFeedback(.selection, trigger: model.weekOffset)
            if model.week.isEmpty {
                SolidCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label {
                            Text("이 주 공연 데이터 없음").font(.headline)
                        } icon: {
                            Image(systemName: "calendar.badge.exclamationmark").foregroundStyle(StatusTone.warning.color)
                        }
                        if model.hasAnyDatedPerformance {
                            Button { model.jumpToNearestWeekWithData() } label: {
                                Label("공연 있는 주 보기", systemImage: "calendar.badge.clock")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("home.week.jump")
                        }
                        if model.weekOffset != 0 {
                            Button { model.weekOffset = 0 } label: {
                                Label("이번 주", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            } else {
                ForEach(model.week) { performance in
                    NavigationLink(value: performance) {
                        PerformanceRow(performance: performance, venueName: environment.venue(performance.venueID)?.name.text())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.performance.\(performance.id)")
                }
                if model.weekOffset != 0 {
                    Button { model.weekOffset = 0 } label: {
                        Label("이번 주", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func section(title: LocalizedStringKey, items: [Performance]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title)
            ForEach(items) { performance in
                NavigationLink(value: performance) {
                    PerformanceRow(performance: performance, venueName: environment.venue(performance.venueID)?.name.text())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct PerformanceRow: View {
    var performance: Performance
    var venueName: String?

    var body: some View {
        SolidCard(padding: 12) {
            AdaptiveStack(spacing: 14, verticalAlignment: .top) {
                PosterThumbnail(url: performance.imageURL)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: performance.title)
                        .font(.headline)
                        .multilineTextAlignment(.leading)
                        .compactLines(2)
                    if !performance.dateText.isEmpty {
                        Label { Text(verbatim: performance.dateText) } icon: { Image(systemName: "calendar") }
                            .font(.subheadline)
                            .foregroundStyle(Color.subtleText)
                    }
                    Label {
                        if let venueName { Text(verbatim: venueName) }
                        else if let text = performance.venueText { Text(verbatim: text) }
                        else { Text("공연장 정보 없음") }
                    } icon: {
                        Image(systemName: "mappin.and.ellipse")
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color.subtleText)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("공연 상세로 이동합니다.")
    }
}

struct PosterThumbnail: View {
    var url: URL?
    var width: CGFloat = 64

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFill()
            default:
                ZStack {
                    Color(.tertiarySystemFill)
                    Image(systemName: "music.mic").font(.title2).foregroundStyle(Color.subtleText)
                }
            }
        }
        .frame(width: width, height: width * 1.35)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - 공연 상세

struct PerformanceDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query private var booked: [BookedPerformance]
    var performance: Performance
    @State private var bookingMessage: String?
    @State private var working = false

    private var venue: Venue? { environment.venue(performance.venueID) }
    private var isBooked: Bool { booked.contains { $0.performanceID == performance.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AdaptiveStack(spacing: 16, verticalAlignment: .top) {
                    PosterThumbnail(url: performance.imageURL, width: 110)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: performance.title).font(.title3.weight(.bold)).compactLines(2)
                        if let artist = performance.artist { Text(verbatim: artist).font(.body).foregroundStyle(Color.subtleText) }
                        if !performance.dateText.isEmpty {
                            Label { Text(verbatim: performance.dateText) } icon: { Image(systemName: "calendar") }
                        }
                        Label {
                            if let venue { Text(verbatim: venue.name.text()) }
                            else if let text = performance.venueText { Text(verbatim: text) }
                            else { Text("공연장 정보 없음") }
                        } icon: { Image(systemName: "mappin.and.ellipse") }
                    }
                }

                if let bookingMessage {
                    SolidCard {
                        Label {
                            Text(verbatim: bookingMessage).font(.subheadline.weight(.semibold))
                        } icon: {
                            Image(systemName: "bell.badge").foregroundStyle(.tint)
                        }
                    }
                    .accessibilityIdentifier("detail.bookingMessage")
                }

                if let venue {
                    VenueFeatureGrid(venue: venue)
                } else {
                    SolidCard {
                        Label {
                            Text("공연장 정보 없음. 공연장 탭에서 골라 주세요.").font(.subheadline)
                        } icon: {
                            Image(systemName: "questionmark.circle").foregroundStyle(StatusTone.info.color)
                        }
                    }
                }

            }
            .padding(20)
        }
        .background(AppBackground())
        .navigationTitle("공연 상세")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                if let url = performance.detailURL {
                    PrimaryActionButton(title: "예매하러 가기", systemImage: "ticket", hint: "예매 사이트를 엽니다.") { openURL(url) }
                        .accessibilityIdentifier("detail.openBooking")
                }
                Button {
                    Task { await toggleBooking() }
                } label: {
                    Label(isBooked ? "예매 표시 해제" : "예매했어요", systemImage: isBooked ? "bookmark.slash" : "bookmark")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(working)
                .accessibilityHint("공연 당일에 주차 상황과 추천 도착 시각을 알려 드립니다.")
                .accessibilityIdentifier("detail.bookButton")
            }
        }
        .sensoryFeedback(.success, trigger: isBooked)
    }

    private func toggleBooking() async {
        working = true
        defer { working = false }
        if let existing = booked.first(where: { $0.performanceID == performance.id }) {
            modelContext.delete(existing)
            try? modelContext.save()
            environment.notifications.cancel(performanceID: performance.id)
            if environment.shared.booked?.performanceID == performance.id { environment.shared.booked = nil }
            WidgetRefresher.reload()
            bookingMessage = String(localized: "예매 표시를 해제했습니다.")
            return
        }
        modelContext.insert(BookedPerformance(performanceID: performance.id, title: performance.title, venueID: performance.venueID,
                                              venueText: performance.venueText, date: performance.startDate))
        try? modelContext.save()
        let summary = await BookingAdvisor.summary(for: performance, environment: environment)
        environment.shared.booked = summary
        WidgetRefresher.reload()
        let fireDate = await environment.notifications.scheduleDayOf(summary: summary)
        var lines: [String] = []
        if let hour = summary.recommendedArrivalHour {
            lines.append(String(localized: "추천 도착: \(hour)시 이전 (주차 혼잡 기록 기준)"))
        } else {
            lines.append(String(localized: "추천 도착 시각: 기록 부족"))
        }
        if let fireDate {
            lines.append(String(localized: "알림 예약: \(fireDate.formatted(date: .abbreviated, time: .shortened))"))
        } else if performance.startDate == nil || (performance.startDate ?? .distantPast) < .now {
            lines.append(String(localized: "지난 공연이라 알림은 예약하지 않았습니다."))
        } else {
            lines.append(String(localized: "알림 권한이 없어 알림은 예약하지 못했습니다."))
        }
        bookingMessage = lines.joined(separator: "\n")
    }
}

/// 예매한 공연의 추천 도착 시각과 가까운 주차장을 계산한다.
enum BookingAdvisor {
    @MainActor
    static func summary(for performance: Performance, environment: AppEnvironment) async -> BookedPerformanceSummary {
        let records = await environment.parking.congestion().value
        var hour: Int?
        if let date = performance.startDate {
            let weekday = Calendar.seoul.component(.weekday, from: date)
            hour = CongestionAnalysis.recommendedArrivalHour(records, weekday: weekday)
        }
        let lot = ParkingAdvisor.rank(park: environment.venues.park, venueID: performance.venueID).first { $0.isOfficialNearest }
        return BookedPerformanceSummary(performanceID: performance.id, title: performance.title,
                                        venueName: environment.venue(performance.venueID)?.name.text() ?? performance.venueText,
                                        date: performance.startDate, recommendedArrivalHour: hour,
                                        recommendedLot: lot?.lot.name.text())
    }
}
