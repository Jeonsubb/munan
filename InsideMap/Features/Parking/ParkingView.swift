import Charts
import SwiftUI

/// 목적 공연장 기준으로 주차장을 정렬한다.
/// 주차구역의 좌표는 공개 자료에 없으므로, 좌표가 있으면 직선거리순, 없으면 공식 주차 안내에 적힌 순서를 쓴다.
enum ParkingAdvisor {
    struct Suggestion: Identifiable, Hashable {
        var lot: ParkingLot
        /// 공연장까지의 직선거리(미터). 좌표가 없으면 nil.
        var distanceM: Double?
        /// 공식 주차 안내에 이 공연장에서 "가장 가까운 주차장"으로 적혀 있는지
        var isOfficialNearest = false
        /// 공식 주차 안내의 이용 구역 표에 이 공연장과 함께 적혀 있는지
        var isListedForVenue = false
        var id: String { lot.id }
    }

    static func rank(park: Park, venueID: String?) -> [Suggestion] {
        let location = venueID.flatMap { park.location(of: $0) }
        let listed = location?.nearestLots ?? []
        let suggestions = park.parkingLots.map { lot -> Suggestion in
            var distance: Double?
            if let lat = lot.lat, let lon = lot.lon, let vLat = location?.lat, let vLon = location?.lon {
                distance = Geo.distanceMeters(lat1: lat, lon1: lon, lat2: vLat, lon2: vLon)
            }
            return Suggestion(lot: lot, distanceM: distance, isOfficialNearest: listed.first == lot.id,
                              isListedForVenue: listed.contains(lot.id))
        }
        return suggestions.sorted { a, b in
            if a.isOfficialNearest != b.isOfficialNearest { return a.isOfficialNearest }
            switch (a.distanceM, b.distanceM) {
            case let (x?, y?): if x != y { return x < y }
            case (_?, nil): return true
            case (nil, _?): return false
            default: break
            }
            let ia = listed.firstIndex(of: a.lot.id) ?? Int.max, ib = listed.firstIndex(of: b.lot.id) ?? Int.max
            if ia != ib { return ia < ib }
            return a.lot.id.compare(b.lot.id, options: .numeric) == .orderedAscending
        }
    }
}

extension CongestionLevel {
    var title: LocalizedStringResource {
        switch self {
        case .smooth: return "원활"
        case .busy: return "혼잡"
        case .full: return "만차"
        }
    }

    var symbolName: String {
        switch self {
        case .smooth: return "checkmark.circle.fill"
        case .busy: return "exclamationmark.circle.fill"
        case .full: return "xmark.octagon.fill"
        }
    }

    var tone: StatusTone {
        switch self {
        case .smooth: return .ok
        case .busy: return .warning
        case .full: return .danger
        }
    }
}

@MainActor
@Observable
final class ParkingViewModel {
    var realtime: Loaded<ParkingRealtime>?
    var congestion: Loaded<[CongestionRecord]>?
    var isRefreshing = false
    var weekday: Int = Calendar.seoul.component(.weekday, from: Date())
    var lotFilter: String?

    func load(using repository: any ParkingRepository, force: Bool = false) async {
        isRefreshing = true
        congestion = await repository.congestion()
        realtime = await repository.realtime(forceRefresh: force)
        isRefreshing = false
    }

    var records: [CongestionRecord] { congestion?.value ?? [] }
    var lots: [String] { CongestionAnalysis.lots(in: records) }

    var dayBuckets: [CongestionBucket] {
        CongestionAnalysis.buckets(records, lot: lotFilter).filter { $0.weekday == weekday }
    }

    func tendency(lot: String, weekday: Int, hour: Int) -> CongestionBucket? {
        CongestionAnalysis.buckets(records, lot: lot).first { $0.weekday == weekday && $0.hour == hour }
    }

    var recommendedHour: Int? { CongestionAnalysis.recommendedArrivalHour(records, weekday: weekday) }
}

struct ParkingView: View {
    @Environment(AppEnvironment.self) private var environment
    var targetVenueID: String?
    @State private var model = ParkingViewModel()
    @State private var selectedVenueID: String?

    private var venueID: String? { selectedVenueID ?? targetVenueID }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                realtimeCard
                venuePicker
                lotSection
                trendSection
                if let realtime = model.realtime {
                    DataSourceFooter(datasets: realtime.datasets, origin: realtime.origin, fetchedAt: realtime.fetchedAt,
                                     fallbackReason: realtime.fallbackReason)
                }
                if let congestion = model.congestion {
                    DataSourceFooter(datasets: congestion.datasets, origin: congestion.origin, fetchedAt: nil,
                                     fallbackReason: congestion.fallbackReason)
                }
            }
            .padding(20)
        }
        .background(AppBackground())
        .navigationTitle("주차")
        .refreshable { await model.load(using: environment.parking, force: true) }
        .task {
            if selectedVenueID == nil { selectedVenueID = targetVenueID }
            if model.realtime == nil { await model.load(using: environment.parking) }
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                PrimaryActionButton(title: "새로 고침", systemImage: "arrow.clockwise", hint: "실시간 주차 대수를 다시 불러옵니다.") {
                    Task { await model.load(using: environment.parking, force: true) }
                }
                .disabled(model.isRefreshing)
                .accessibilityIdentifier("parking.refresh")
            }
        }
        .sensoryFeedback(.impact, trigger: model.realtime?.fetchedAt)
    }

    // MARK: 실시간

    private var realtimeCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                AdaptiveStack(spacing: 8) {
                    Label("지금 주차된 차량", systemImage: "car.fill").font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    if let origin = model.realtime?.origin { InfoBadge(kind: origin.badgeKind) }
                }
                if let realtime = model.realtime {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(realtime.value.parkedCount)대")
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("parking.count")
                        Spacer(minLength: 0)
                        InfoButton(title: "이 숫자의 뜻", lines: [
                            String(localized: "동2문·남2문·북2문 주차구역을 합친 값입니다. 이 데이터는 문별 대수와 전체 주차면 수를 제공하지 않습니다."),
                            String(localized: "장기 주차 차량은 출차 기록이 없어 실제보다 많게 집계될 수 있습니다(제공기관 안내)."),
                        ])
                    }
                    Text("동2·남2·북2문 합산").font(.subheadline).foregroundStyle(.primary)
                } else {
                    ProgressView("주차 현황을 불러오는 중입니다.")
                }
            }
        }
    }

    // MARK: 공연장 선택과 주차장 추천

    private var venuePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "어느 공연장에 가시나요?")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(environment.venues.venues) { venue in
                        FilterChip(title: venue.name.text(), isSelected: venueID == venue.id) { selectedVenueID = venue.id }
                            .accessibilityIdentifier("parking.venue.\(venue.id)")
                    }
                }
                .padding(.vertical, 2)
            }
            .sensoryFeedback(.selection, trigger: selectedVenueID)
        }
    }

    private var lotSection: some View {
        let suggestions = ParkingAdvisor.rank(park: environment.venues.park, venueID: venueID)
        let hour = Calendar.seoul.component(.hour, from: Date())
        let weekday = Calendar.seoul.component(.weekday, from: Date())
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(title: "추천 주차장")
                InfoButton(title: "추천 기준", lines: [
                    String(localized: "공식 주차 안내에 적힌 주차장을 먼저 보여 줍니다. 주차구역의 좌표는 공개 자료에 없어 거리순 정렬은 하지 않습니다."),
                    String(localized: "장애인 주차면 수와 위치는 공개 데이터에 없습니다."),
                    String(localized: "혼잡 경향은 주차장 혼잡도 정보에 기록된, 지금과 같은 요일·시간대의 등급입니다."),
                ])
            }
            if suggestions.isEmpty {
                SolidCard { Text("주차장 위치 데이터가 아직 없습니다.").font(.subheadline) }
            }
            ForEach(suggestions.prefix(3)) { suggestion in
                LotRow(rank: nil, suggestion: suggestion,
                       gateName: environment.venues.park.points.first { $0.id == suggestion.lot.gate }?.name.text() ?? suggestion.lot.gate,
                       bucket: model.tendency(lot: suggestion.lot.id, weekday: weekday, hour: hour))
            }
            if suggestions.count > 3 {
                DisclosureGroup {
                    VStack(spacing: 10) {
                        ForEach(suggestions.dropFirst(3)) { suggestion in
                            LotRow(rank: nil, suggestion: suggestion,
                                   gateName: environment.venues.park.points.first { $0.id == suggestion.lot.gate }?.name.text() ?? suggestion.lot.gate,
                                   bucket: model.tendency(lot: suggestion.lot.id, weekday: weekday, hour: hour))
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("주차장 \(suggestions.count - 3)곳 더 보기").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                .accessibilityIdentifier("parking.moreLots")
            }
        }
    }

    // MARK: 혼잡 경향

    private var trendSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "언제 붐비나요?")
                InfoButton(title: "혼잡 경향의 기준", lines: [
                    String(localized: "주차장 혼잡도 정보에 기록된 등급(원활, 혼잡, 만차)의 횟수를 요일과 시각별로 센 것입니다."),
                    String(localized: "원본 데이터의 등록시간은 분과 초 자리에 날짜가 들어 있어 시(時) 단위로만 집계했습니다."),
                ])
            }
            SolidCard {
                VStack(alignment: .leading, spacing: 14) {
                    PickerRow(title: "요일", systemImage: "calendar", value: Self.weekdayName(model.weekday), identifier: "parking.weekdayPicker") {
                        Picker("요일", selection: $model.weekday) {
                            ForEach(1...7, id: \.self) { day in
                                Text(verbatim: Self.weekdayName(day)).tag(day)
                            }
                        }
                    }
                    PickerRow(title: "주차구역", systemImage: "parkingsign", value: model.lotFilter ?? String(localized: "전체 주차구역"), identifier: "parking.lotPicker") {
                        Picker("주차구역", selection: $model.lotFilter) {
                            Text("전체 주차구역").tag(String?.none)
                            ForEach(model.lots, id: \.self) { lot in
                                Text(verbatim: lot).tag(String?.some(lot))
                            }
                        }
                    }

                    if model.dayBuckets.isEmpty {
                        Text("이 요일의 기록 없음").font(.subheadline).foregroundStyle(Color.subtleText)
                    } else {
                        CongestionChart(buckets: model.dayBuckets)
                        Label { Text(verbatim: trendSummary).font(.headline) } icon: { Image(systemName: "clock.badge.checkmark").foregroundStyle(.tint) }
                        DisclosureGroup {
                            CongestionTable(buckets: model.dayBuckets)
                        } label: {
                            Text("표로 보기").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        }
                    }
                }
            }
        }
    }

    private var trendSummary: String {
        let name = Self.weekdayName(model.weekday)
        guard let hour = model.recommendedHour else {
            return String(localized: "\(name): 추천 도착 시각 기록 부족")
        }
        return String(localized: "\(name): \(hour)시 이전 도착 추천")
    }

    static func weekdayName(_ weekday: Int) -> String {
        var calendar = Calendar.seoul
        calendar.locale = Locale.current
        let symbols = calendar.weekdaySymbols
        return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : "\(weekday)"
    }
}

private struct LotRow: View {
    var rank: Int?
    var suggestion: ParkingAdvisor.Suggestion
    var gateName: String?
    var bucket: CongestionBucket?

    var body: some View {
        SolidCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: suggestion.lot.name.text().isEmpty ? suggestion.lot.id : suggestion.lot.name.text())
                            .font(.headline)
                        FlowLayout(spacing: 8) {
                            if suggestion.isOfficialNearest {
                                InfoBadge(kind: .verified, title: "가장 가까움 (공식 안내)")
                            } else if suggestion.isListedForVenue {
                                InfoBadge(kind: .verified, title: "이 공연장 이용 구역")
                            }
                            if !suggestion.lot.verified { InfoBadge(kind: .needsCheck) }
                        }
                    }
                    Spacer(minLength: 0)
                    if let note = suggestion.lot.note?.text(), !note.isEmpty {
                        InfoButton(title: "이 안내의 근거", lines: [note])
                    }
                }
                FlowLayout(spacing: 14) {
                    if let gate = gateName, !gate.isEmpty {
                        Label { Text(verbatim: gate) } icon: { Image(systemName: "arrow.turn.down.right") }
                            .accessibilityLabel(Text("진입: \(gate)"))
                    }
                    tendency
                }
                .font(.subheadline.weight(.semibold))
            }
        }
    }

    @ViewBuilder
    private var tendency: some View {
        if let bucket, bucket.total >= CongestionAnalysis.minimumSamples, let level = bucket.dominant {
            Label {
                Text("지금 시간대 \(Text(level.title))")
            } icon: {
                Image(systemName: level.symbolName).foregroundStyle(level.tone.color)
            }
        } else {
            Label { Text("혼잡 기록 부족") } icon: { Image(systemName: "questionmark.circle") }
                .foregroundStyle(Color.subtleText)
        }
    }
}

/// 시간대별 혼잡 등급 횟수. 색 외에 막대 위 글자와 아래 표로도 같은 정보를 전달한다.
private struct CongestionChart: View {
    var buckets: [CongestionBucket]

    private struct Segment: Identifiable {
        var hour: Int
        var level: CongestionLevel
        var count: Int
        var id: String { "\(hour)-\(level.rawValue)" }
        var hourLabel: String { String(hour) }
        var levelName: String { String(localized: level.title) }
        var spokenLabel: String { String(localized: "\(hour)시 \(levelName)") }
        var spokenValue: String { String(localized: "\(count)건") }
    }

    private struct Peak: Identifiable {
        var hour: Int
        var total: Int
        var level: CongestionLevel
        var id: Int { hour }
        var hourLabel: String { String(hour) }
    }

    private var segments: [Segment] {
        var result: [Segment] = []
        for bucket in buckets {
            for level in CongestionLevel.allCases {
                result.append(Segment(hour: bucket.hour, level: level, count: bucket.counts[level] ?? 0))
            }
        }
        return result
    }

    private var peaks: [Peak] {
        buckets.compactMap { bucket in
            guard let level = bucket.dominant else { return nil }
            return Peak(hour: bucket.hour, total: bucket.total, level: level)
        }
    }

    private func bar(_ segment: Segment) -> some ChartContent {
        BarMark(x: .value("시각", segment.hourLabel), y: .value("기록 수", segment.count))
            .foregroundStyle(by: .value("등급", segment.levelName))
            .accessibilityLabel(segment.spokenLabel)
            .accessibilityValue(segment.spokenValue)
    }

    private func peakMark(_ peak: Peak) -> some ChartContent {
        PointMark(x: .value("시각", peak.hourLabel), y: .value("기록 수", peak.total))
            .opacity(0)
            .annotation(position: .top, spacing: 2) {
                Image(systemName: peak.level.symbolName)
                    .font(.caption2)
                    .foregroundStyle(peak.level.tone.color)
            }
            .accessibilityHidden(true)
    }

    var body: some View {
        Chart {
            ForEach(segments) { segment in
                bar(segment)
            }
            ForEach(peaks) { peak in
                peakMark(peak)
            }
        }
        .chartForegroundStyleScale([
            String(localized: CongestionLevel.smooth.title): StatusTone.ok.color,
            String(localized: CongestionLevel.busy.title): StatusTone.warning.color,
            String(localized: CongestionLevel.full.title): StatusTone.danger.color,
        ])
        .chartXAxisLabel(String(localized: "시각(시)"))
        .chartYAxisLabel(String(localized: "기록 수(건)"))
        .frame(height: 240)
        .accessibilityIdentifier("parking.chart")
    }
}

private struct CongestionTable: View {
    var buckets: [CongestionBucket]

    static func line(for bucket: CongestionBucket) -> String {
        let smooth = bucket.counts[.smooth] ?? 0
        let busy = bucket.counts[.busy] ?? 0
        let full = bucket.counts[.full] ?? 0
        return String(localized: "원활 \(smooth) · 혼잡 \(busy) · 만차 \(full)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(buckets) { bucket in
                HStack(alignment: .firstTextBaseline) {
                    Text("\(bucket.hour)시").font(.subheadline.weight(.semibold).monospacedDigit()).frame(minWidth: 52, alignment: .leading)
                    Text(verbatim: Self.line(for: bucket))
                        .font(.subheadline.monospacedDigit())
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 6)
    }
}
