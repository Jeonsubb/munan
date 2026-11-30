import PhotosUI
import SwiftUI

@MainActor
@Observable
final class ReportListModel {
    var reports: [Report] = []
    var isLoading = false
    var errorMessage: String?
    var backend: ReportBackend = .device

    func load(store: any ReportStore, venueID: String?) async {
        isLoading = true
        defer { isLoading = false }
        do {
            reports = try await store.list(venueID: venueID)
            errorMessage = nil
        } catch {
            errorMessage = String(localized: "제보를 불러오지 못했습니다.")
        }
        backend = store.backend
    }

    func confirm(_ report: Report, store: any ReportStore) async {
        do {
            let updated = try await store.confirm(reportID: report.id)
            if let index = reports.firstIndex(where: { $0.id == updated.id }) { reports[index] = updated }
            errorMessage = nil
        } catch ReportError.cannotConfirmOwnReport {
            errorMessage = String(localized: "내가 올린 제보는 직접 확인할 수 없습니다.")
        } catch {
            errorMessage = String(localized: "확인을 저장하지 못했습니다.")
        }
        backend = store.backend
    }
}

struct ReportListView: View {
    @Environment(AppEnvironment.self) private var environment
    var venueID: String?
    @State private var model = ReportListModel()
    @State private var showComposer = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                backendNotice
                if let message = model.errorMessage {
                    SolidCard {
                        Label { Text(verbatim: message).font(.subheadline) } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StatusTone.warning.color)
                        }
                    }
                }
                if model.reports.isEmpty && !model.isLoading {
                    EmptyNotice(systemImage: "exclamationmark.bubble", title: "아직 제보가 없습니다",
                                message: "장애물이나 고장을 사진과 함께 알려 주세요.")
                }
                ForEach(model.reports) { report in
                    ReportCard(report: report, venueName: environment.venue(report.venueID)?.name.text(),
                               placeName: environment.venue(report.venueID)?.place(report.placeID ?? "")?.name.text(),
                               backend: model.backend) {
                        Task { await model.confirm(report, store: environment.reports) }
                    }
                }
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("사용자 제보")
        .task { await model.load(store: environment.reports, venueID: venueID) }
        .refreshable { await model.load(store: environment.reports, venueID: venueID) }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                PrimaryActionButton(title: "제보하기", systemImage: "plus.bubble", hint: "장애물이나 고장을 사진과 함께 신고합니다.") {
                    showComposer = true
                }
                .accessibilityIdentifier("reports.compose")
            }
        }
        .sheet(isPresented: $showComposer) {
            ReportComposer(initialVenueID: venueID) {
                Task { await model.load(store: environment.reports, venueID: venueID) }
            }
        }
    }

    private var backendNotice: some View {
        HStack {
            InfoBadge(kind: model.backend == .cloudKit ? .verified : .needsCheck,
                      title: model.backend == .cloudKit ? "iCloud로 공유 중" : "이 기기에만 저장")
            Spacer(minLength: 0)
            InfoButton(title: "제보는 어디에 저장되나요?", lines: [
                model.backend == .cloudKit
                    ? String(localized: "제보는 iCloud 공개 데이터베이스에 저장되어 다른 사용자와 공유됩니다. 이름이나 연락처는 수집하지 않습니다.")
                    : String(localized: "지금은 이 기기에만 저장됩니다. iCloud 설정이 없는 환경이어서 다른 사용자와 공유되지 않습니다."),
                String(localized: "다른 사용자가 같은 문제를 확인하면 \"확인됨\" 표시가 붙습니다."),
            ])
        }
        .accessibilityIdentifier("reports.backendNotice")
    }
}

private struct ReportCard: View {
    var report: Report
    var venueName: String?
    var placeName: String?
    var backend: ReportBackend
    var onConfirm: () -> Void

    var body: some View {
        SolidCard {
            VStack(alignment: .leading, spacing: 10) {
                AdaptiveStack(spacing: 8, verticalAlignment: .firstTextBaseline) {
                    Label { Text(report.category.title).font(.headline) } icon: { Image(systemName: report.category.symbolName) }
                    Spacer(minLength: 8)
                    if report.isConfirmed {
                        InfoBadge(kind: .confirmed, title: "확인됨 \(report.confirmations)")
                    }
                }
                Text(verbatim: [venueName, placeName].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(Color.subtleText)
                if !report.text.isEmpty { Text(verbatim: report.text).font(.body) }
                if let data = report.photo, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityLabel(Text("제보에 첨부된 사진"))
                }
                Text(report.createdAt, format: .dateTime.month().day().hour().minute())
                    .font(.footnote)
                    .foregroundStyle(Color.subtleText)
                if report.confirmedByMe {
                    Label("내가 확인함", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold))
                } else if !(report.isMine && backend == .cloudKit) {
                    Button(action: onConfirm) {
                        Label("나도 확인함", systemImage: "hand.thumbsup").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityHint("같은 문제를 현장에서 확인했다고 표시합니다.")
                    .accessibilityIdentifier("reports.confirm")
                }
            }
        }
        .sensoryFeedback(.success, trigger: report.confirmations)
    }
}

struct ReportComposer: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    var initialVenueID: String?
    var onSubmitted: () -> Void
    @State private var venueID: String?
    @State private var placeID: String?
    @State private var category: ReportCategory = .obstacle
    @State private var text = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var venue: Venue? { environment.venue(venueID) }
    private var places: [VenuePlace] { (venue?.places ?? []).filter { $0.kind != .concourse } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("공연장", selection: $venueID) {
                        ForEach(environment.venues.venues) { venue in
                            Text(verbatim: venue.name.text()).tag(String?.some(venue.id))
                        }
                    }
                    .accessibilityIdentifier("composer.venue")
                    Picker("위치", selection: $placeID) {
                        Text("위치 선택 안 함").tag(String?.none)
                        ForEach(places) { place in
                            Text(verbatim: "\(venue?.floor(place.floor)?.name.text() ?? "") \(place.name.text())").tag(String?.some(place.id))
                        }
                    }
                    .accessibilityIdentifier("composer.place")
                    Picker("종류", selection: $category) {
                        ForEach(ReportCategory.allCases) { category in
                            Label { Text(category.title) } icon: { Image(systemName: category.symbolName) }.tag(category)
                        }
                    }
                    .accessibilityIdentifier("composer.category")
                }
                Section {
                    TextField("무엇이 어떻게 막혀 있는지 적어 주세요.", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityIdentifier("composer.text")
                } header: {
                FormHeader(title: "내용")
            }
                Section {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photoData == nil ? "사진 선택" : "사진 바꾸기", systemImage: "photo").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("composer.photoPicker")
                    if let photoData, let image = UIImage(data: photoData) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityLabel(Text("선택한 사진"))
                    }
                    Text("다른 사람의 얼굴이 나오지 않게 해 주세요.")
                        .font(.footnote)
                        .foregroundStyle(Color.subtleText)
                } header: {
                FormHeader(title: "사진")
            }
                if let errorMessage {
                    Section { Text(verbatim: errorMessage).foregroundStyle(StatusTone.danger.color) }
                }
            }
            .navigationTitle("제보하기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    PrimaryActionButton(title: "제보 보내기", systemImage: "paperplane", hint: nil) {
                        Task { await submit() }
                    }
                    .disabled(isSubmitting || venueID == nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("composer.submit")
                }
            }
            .onAppear { if venueID == nil { venueID = initialVenueID ?? environment.venues.venues.first?.id } }
            .onChange(of: venueID) { placeID = nil }
            .onChange(of: photoItem) {
                Task {
                    guard let raw = try? await photoItem?.loadTransferable(type: Data.self) else { return }
                    photoData = Self.downscaled(raw)
                }
            }
        }
    }

    private func submit() async {
        guard let venueID else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            _ = try await environment.reports.submit(ReportDraft(venueID: venueID, placeID: placeID, category: category,
                                                                 text: text.trimmingCharacters(in: .whitespacesAndNewlines), photo: photoData))
            onSubmitted()
            dismiss()
        } catch {
            errorMessage = String(localized: "제보를 저장하지 못했습니다. 잠시 뒤에 다시 시도해 주세요.")
        }
    }

    /// 저장 용량과 전송량을 줄이기 위해 긴 변을 1280px로 줄인다. 위치 정보 등 사진의 부가 정보는 이 과정에서 빠진다.
    static func downscaled(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 1280 / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.8)
    }
}
