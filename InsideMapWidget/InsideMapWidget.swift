import SwiftUI
import WidgetKit

struct ParkingEntry: TimelineEntry {
    let date: Date
    /// 실시간 주차현황(15168686)의 주차 대수. 불러오지 못했으면 nil.
    let parkedCount: Int?
    let booked: BookedPerformanceSummary?
}

struct ParkingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ParkingEntry {
        ParkingEntry(date: .now, parkedCount: nil, booked: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (ParkingEntry) -> Void) {
        if context.isPreview {
            // 위젯 고르기 화면의 미리보기. 실제 API에서 받아 둔 표본 값(2026-11-30, 1,054대)을 보여 준다.
            completion(ParkingEntry(date: .now, parkedCount: 1054, booked: nil))
            return
        }
        Task { completion(await Self.loadEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<ParkingEntry>) -> Void) {
        Task {
            let entry = await Self.loadEntry()
            // 시스템이 허용하는 범위에서 약 15분마다 다시 불러온다.
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }

    static func loadEntry() async -> ParkingEntry {
        let config = AppConfig.current
        let count = try? await ParkingAPIClient(apiKey: config.parkingAPIKey).fetch().parkedCount
        return ParkingEntry(date: .now, parkedCount: count, booked: SharedStore(appGroupID: config.appGroupID).booked)
    }
}

struct ParkingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: ParkingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("올림픽공원 주차", systemImage: "parkingsign.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let count = entry.parkedCount {
                Text("\(count)대")
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .minimumScaleFactor(0.6)
                Text("동2·남2·북2문 합산")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("주차 현황을 불러오지 못했습니다")
                    .font(.footnote.weight(.semibold))
            }
            Spacer(minLength: 0)
            if let booked = entry.booked {
                if family != .systemSmall {
                    Text(verbatim: booked.title).font(.footnote.weight(.semibold)).lineLimit(1)
                }
                if let hour = booked.recommendedArrivalHour {
                    Label("추천 도착 \(hour)시 이전", systemImage: "clock")
                        .font(.caption.weight(.semibold))
                } else {
                    Label("추천 도착 시각 기록 부족", systemImage: "clock.badge.questionmark")
                        .font(.caption)
                }
            } else {
                Text("예매한 공연을 표시하면 추천 도착 시각이 나옵니다")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(.fill.tertiary, for: .widget)
        .accessibilityElement(children: .combine)
    }
}

struct ParkingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ParkingWidget", provider: ParkingProvider()) { entry in
            ParkingWidgetView(entry: entry)
        }
        .configurationDisplayName("공연 당일 주차")
        .description("올림픽공원의 실시간 주차 대수와 예매한 공연의 추천 도착 시각을 보여 줍니다.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct InsideMapWidgetBundle: WidgetBundle {
    var body: some Widget {
        ParkingWidget()
    }
}
