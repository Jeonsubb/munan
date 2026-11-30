import SwiftData
import SwiftUI
import UIKit

/// 이동 유형 선택. 홈과 설정에서 연다(처음 실행할 때는 앱 소개의 마지막 장에서 고른다).
struct MobilityOnboardingView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var choice: MobilityType?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("어떻게 이동하시나요?").font(.title.weight(.bold))
                    ForEach(MobilityType.allCases) { type in
                        Button {
                            choice = type
                        } label: {
                            MobilityRow(type: type, isSelected: (choice ?? environment.mobility) == type)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits((choice ?? environment.mobility) == type ? .isSelected : [])
                        .accessibilityIdentifier("mobility.\(type.rawValue)")
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    PrimaryActionButton(title: "선택 완료", systemImage: "checkmark", hint: nil) {
                        environment.mobility = choice ?? environment.mobility
                        environment.hasChosenMobility = true
                        dismiss()
                    }
                    .accessibilityIdentifier("mobility.confirm")
                }
            }
            .sensoryFeedback(.selection, trigger: choice)
        }
    }
}

/// 이동 유형 한 줄. 긴 안내 문구는 경로 화면의 "i" 버튼 안에 있다.
struct MobilityRow: View {
    var type: MobilityType
    var isSelected: Bool

    var body: some View {
        SolidCard(padding: 14) {
            HStack(spacing: 14) {
                Image(systemName: type.symbolName)
                    .font(.title)
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                Text(type.title).font(.title3.weight(.semibold))
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.subtleText)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.accentColor, lineWidth: isSelected ? 2.5 : 0))
        .accessibilityElement(children: .combine)
    }
}

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query(sort: \FavoriteZone.addedAt, order: .reverse) private var favorites: [FavoriteZone]
    @Query(sort: \BookedPerformance.addedAt, order: .reverse) private var booked: [BookedPerformance]
    @State private var showMobility = false
    @State private var showGuide = false
    @State private var previewMessage: String?

    var body: some View {
        Form {
            Section {
                Button {
                    showMobility = true
                } label: {
                    HStack {
                        Label { Text(environment.mobility.title) } icon: { Image(systemName: environment.mobility.symbolName) }
                        Spacer()
                        Text("바꾸기").foregroundStyle(Color.subtleText)
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("settings.mobility")
                Text(environment.mobility.guidance).font(.footnote).foregroundStyle(Color.subtleText)
            } header: {
                FormHeader(title: "이동 유형")
            }

            Section {
                if favorites.isEmpty {
                    Text("동선 화면에서 좌석 구역을 즐겨찾기에 저장할 수 있습니다.").font(.subheadline).foregroundStyle(Color.subtleText)
                }
                ForEach(favorites) { favorite in
                    let venue = environment.venue(favorite.venueID)
                    let zone = venue?.seatZones.first { $0.id == favorite.zoneID }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: zone?.name.text() ?? favorite.zoneID).font(.body)
                        Text(verbatim: venue?.name.text() ?? favorite.venueID).font(.footnote).foregroundStyle(Color.subtleText)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                .onDelete { offsets in
                    offsets.map { favorites[$0] }.forEach(modelContext.delete)
                    try? modelContext.save()
                }
            } header: {
                FormHeader(title: "즐겨찾는 좌석 구역")
            }

            Section {
                if booked.isEmpty {
                    Text("공연 상세에서 \"예매한 공연으로 표시\"를 누르면 당일 알림을 받을 수 있습니다.").font(.subheadline).foregroundStyle(Color.subtleText)
                }
                ForEach(booked) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.title).font(.body)
                        if let date = item.date {
                            Text(date, format: .dateTime.year().month().day().weekday()).font(.footnote).foregroundStyle(Color.subtleText)
                        }
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                Button {
                    Task { await sendPreview() }
                } label: {
                    Label("알림 문구 미리 받아 보기", systemImage: "bell.badge").frame(minHeight: 44)
                }
                .accessibilityIdentifier("settings.previewNotification")
                if let previewMessage {
                    Text(verbatim: previewMessage).font(.footnote).foregroundStyle(Color.subtleText)
                }
            } header: {
                FormHeader(title: "예매한 공연과 알림")
            }

            Section {
                Button {
                    showGuide = true
                } label: {
                    Label("앱 소개 다시 보기", systemImage: "questionmark.circle").frame(minHeight: 44)
                }
                .accessibilityIdentifier("settings.guide")
            } header: {
                FormHeader(title: "앱 소개")
            }

            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("시스템 설정에서 앱 언어 바꾸기", systemImage: "globe").frame(minHeight: 44)
                }
                Text("한국어와 영어를 지원합니다. 영어에서는 영문 공연정보 데이터를 사용합니다.").font(.footnote).foregroundStyle(Color.subtleText)
            } header: {
                FormHeader(title: "언어")
            }

            Section {
                dataRow("실시간 주차현황 (15168686)", ok: environment.config.parkingAPIKey != nil && !environment.launch.forceSampleData)
                dataRow("공연·혼잡도 파일데이터 API (공공데이터포털)", ok: environment.config.dataGoKrServiceKey != nil && !environment.launch.forceSampleData)
                dataRow("올림픽공원 공연정보 API (3037877)", ok: environment.config.kcisaServiceKey != nil && !environment.launch.forceSampleData)
                Text("인증키가 없는 데이터는 앱에 들어 있는 샘플(공공데이터포털에서 내려받은 실제 파일)로 표시하고 화면에 \"샘플 데이터\"라고 적습니다.")
                    .font(.footnote)
                    .foregroundStyle(Color.subtleText)
            } header: {
                FormHeader(title: "데이터 상태")
            }

            Section {
                Text("휠체어석, 엘리베이터, 화장실, 대피로의 위치는 공개 데이터에 없어 공식 평면도에서 읽어 옮겼습니다. 공식 자료에 글자로 명시되지 않은 항목은 \"현장 확인 필요\"로 표시합니다.")
                    .font(.footnote)
                Text("경사와 문 폭은 공개된 자료가 없어 표시하지 않습니다. 소요 시간은 가정한 이동 속도로 계산한 추정값입니다.")
                    .font(.footnote)
            } header: {
                FormHeader(title: "이 앱의 한계")
            }
        }
        .navigationTitle("설정")
        .sheet(isPresented: $showMobility) { MobilityOnboardingView() }
        .sheet(isPresented: $showGuide) { GuideView(isReplay: true) }
    }

    private func dataRow(_ title: LocalizedStringKey, ok: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            Label {
                Text(ok ? "실시간 호출" : "샘플 데이터").font(.subheadline.weight(.semibold))
            } icon: {
                Image(systemName: ok ? "dot.radiowaves.left.and.right" : "doc.badge.clock")
                    .foregroundStyle(ok ? StatusTone.ok.color : StatusTone.warning.color)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func sendPreview() async {
        let summary: BookedPerformanceSummary
        if let stored = environment.shared.booked {
            summary = stored
        } else if let first = booked.first {
            summary = BookedPerformanceSummary(performanceID: first.performanceID, title: first.title, venueName: first.venueText,
                                               date: first.date, recommendedArrivalHour: nil, recommendedLot: nil)
        } else {
            previewMessage = String(localized: "먼저 공연 상세에서 예매한 공연을 표시해 주세요.")
            return
        }
        let sent = await environment.notifications.sendPreview(summary: summary)
        previewMessage = sent ? String(localized: "몇 초 뒤에 알림이 도착합니다.") : String(localized: "알림 권한이 없어 보내지 못했습니다.")
    }
}
