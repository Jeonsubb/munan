import SwiftUI

@MainActor
@Observable
final class SeatViewModel {
    let venue: Venue
    let config: SceneConfig?
    let controller: VenueSceneController?
    var viewpointID: String?
    var standing = false
    var frontRow = FrontRowConfig()
    var yawOffsetDeg = 0.0
    /// 공연장 구조물(난간, 기둥 등)에 의한 가림을 계산에 넣을지 여부
    var includeStructure = true
    var stage: PlannerObject?
    var others: [PlannerObject] = []
    private(set) var seatedResult: SightlineResult?
    private(set) var standingResult: SightlineResult?

    init(venue: Venue, config: SceneConfig?) {
        self.venue = venue
        self.config = config
        if let file = config?.modelFile {
            controller = VenueSceneController(modelFile: file, hiddenNodes: config?.hiddenNodes ?? [])
        } else {
            controller = nil
        }
        stage = config?.stage.map(PlannerObject.stage(from:))
        viewpointID = config?.viewpoints.first { $0.isWheelchair }?.id ?? config?.viewpoints.first?.id
        syncFrontRow()
    }

    var viewpoints: [SceneConfig.Viewpoint] { config?.viewpoints ?? [] }
    var viewpoint: SceneConfig.Viewpoint? { viewpoints.first { $0.id == viewpointID } ?? viewpoints.first }
    var isAvailable: Bool { controller != nil && viewpoint != nil && stage != nil }

    /// 관람 위치를 바꾸면 그 위치에서 측정해 둔 앞줄 값을 가져온다. 측정값이 없으면 가정값을 유지한다.
    func syncFrontRow() {
        guard let viewpoint else { return }
        if let distance = viewpoint.frontRowDistanceM { frontRow.distance = distance }
        if let drop = viewpoint.frontRowDropM { frontRow.drop = drop }
    }

    var frontRowIsMeasured: Bool { viewpoint?.frontRowDistanceM != nil && viewpoint?.frontRowDropM != nil }

    func refresh(animated: Bool) {
        guard let controller, let viewpoint, let stage else { return }
        let floor = viewpoint.floorPoint
        let eye = SightlineCalculator.eye(atFloor: floor)
        let target = stage.stageTarget
        let wall = SightlineCalculator.standingAudience(viewerFloor: floor, stageCenter: target.floorCenter, config: frontRow)
        let boxes = others.map(\.occluder)
        let mesh: ((Vec3, Vec3) -> Bool)? = includeStructure ? { a, b in controller.meshBlocked(from: a, to: b) } : nil
        seatedResult = SightlineCalculator.visibility(eye: eye, target: target, occluders: boxes, meshBlocked: mesh)
        standingResult = SightlineCalculator.visibility(eye: eye, target: target, occluders: boxes + [wall], meshBlocked: mesh)
        controller.update(stage: stage, others: others, standing: standing ? wall : nil)
        let lookAt = Vec3(target.floorCenter.x, target.floorCenter.y + target.platformHeight + 1.0, target.floorCenter.z)
        controller.setViewerCamera(eye: eye, lookAt: lookAt, yawOffsetDeg: yawOffsetDeg, animated: animated)
    }

    /// 3D 화면과 같은 내용을 글로 옮긴 요약(VoiceOver와 화면 표시에 함께 쓴다).
    var summary: String {
        guard let seatedResult, let standingResult else { return String(localized: "가시 비율을 계산하지 못했습니다.") }
        return String(localized: "무대가 약 \(seatedResult.roundedPercent)% 보임, 앞줄 관객 기립 시 약 \(standingResult.roundedPercent)%")
    }
}

struct SeatViewScreen: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var venue: Venue
    @State private var model: SeatViewModel?

    var body: some View {
        Group {
            if let model {
                if model.isAvailable {
                    content(model)
                } else {
                    unavailable
                }
            } else {
                ProgressView("3D 모델을 여는 중입니다.")
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("3D 좌석 시야")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model == nil {
                let created = SeatViewModel(venue: venue, config: environment.venues.scene(for: venue.id))
                created.refresh(animated: false)
                model = created
            }
        }
    }

    private var unavailable: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EmptyNotice(systemImage: "cube.transparent", title: "3D 시야 준비 중", message: "평면도 기반 안내만 제공합니다.")
                if let seatFloor = venue.floors.first(where: { $0.planImage != nil }) {
                    PlanCanvas(imageName: seatFloor.planImage, aspect: seatFloor.planAspect ?? 1.4, markers: [],
                               summary: String(localized: "\(seatFloor.name.text()) 평면도"))
                }
            }
            .padding(20)
        }
        .accessibilityIdentifier("seatView.unavailable")
    }

    private func content(_ model: SeatViewModel) -> some View {
        @Bindable var model = model
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let controller = model.controller {
                    VenueSceneView(controller: controller)
                        .aspectRatio(4.0 / 3.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(alignment: .bottom) { lookControls(model) }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(Text("3D 좌석 시야"))
                        .accessibilityValue(Text(verbatim: model.summary))
                        .accessibilityIdentifier("seatView.scene")
                }

                resultCard(model)
                // 3D 화면과 같은 내용의 글 요약(글래스 카드 밖의 불투명 배경 위에 둔다).
                Text(verbatim: model.summary)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("seatView.summary")

                SolidCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(isOn: $model.standing) {
                            Label("앞줄 관객 기립", systemImage: "figure.stand")
                                .font(.headline)
                        }
                        .frame(minHeight: 44)
                        .accessibilityHint("앞줄에 키 1.7미터의 관객이 서 있는 상황을 3D 화면에 표시합니다.")
                        .accessibilityIdentifier("seatView.standingToggle")
                        Divider()
                        PickerRow(title: "관람 위치", systemImage: "figure.roll", value: model.viewpoint?.name.text() ?? "", identifier: "seatView.viewpointPicker") {
                            Picker("관람 위치", selection: $model.viewpointID) {
                                ForEach(model.viewpoints) { viewpoint in
                                    Text(verbatim: viewpoint.name.text()).tag(String?.some(viewpoint.id))
                                }
                            }
                        }
                        if let viewpoint = model.viewpoint {
                            HStack {
                                VerificationBadge(verified: viewpoint.verified)
                                Spacer(minLength: 0)
                                if let note = viewpoint.note?.text(), !note.isEmpty {
                                    InfoButton(title: "이 위치의 근거", lines: [note])
                                }
                            }
                        }
                    }
                }

                assumptions(model)
            }
            .padding(20)
        }
        .onChange(of: model.standing) { model.refresh(animated: !reduceMotion) }
        .onChange(of: model.viewpointID) {
            model.yawOffsetDeg = 0
            model.syncFrontRow()
            model.refresh(animated: !reduceMotion)
        }
        .onChange(of: model.frontRow) { model.refresh(animated: false) }
        .onChange(of: model.includeStructure) { model.refresh(animated: false) }
        .sensoryFeedback(.impact(weight: .light), trigger: model.standing)
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                NavigationLink(value: VenueRoute.route(venue.id)) {
                    Label("이 자리까지 가는 길", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("seatView.toRoute")
            }
        }
    }

    private func lookControls(_ model: SeatViewModel) -> some View {
        HStack(spacing: 12) {
            Button {
                model.yawOffsetDeg = min(model.yawOffsetDeg + 20, 80)
                model.refresh(animated: !reduceMotion)
            } label: {
                Image(systemName: "arrow.turn.up.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("왼쪽으로 둘러보기"))
            Button {
                model.yawOffsetDeg = 0
                model.refresh(animated: !reduceMotion)
            } label: {
                Image(systemName: "scope").frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("무대 정면 보기"))
            Button {
                model.yawOffsetDeg = max(model.yawOffsetDeg - 20, -80)
                model.refresh(animated: !reduceMotion)
            } label: {
                Image(systemName: "arrow.turn.up.right").frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("오른쪽으로 둘러보기"))
        }
        .font(.headline)
        .foregroundStyle(.primary)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(6)
        .background(Color(.systemBackground), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1))
        .padding(10)
    }

    private func resultCard(_ model: SeatViewModel) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("무대가 보이는 정도", systemImage: "eye").font(.subheadline.weight(.semibold))
                AdaptiveStack(spacing: 20, verticalAlignment: .top) {
                    ratioColumn(title: "앞줄이 앉았을 때", result: model.seatedResult, symbol: "figure.seated.side.right")
                    ratioColumn(title: "앞줄이 일어서면", result: model.standingResult, symbol: "figure.stand")
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func ratioColumn(title: LocalizedStringKey, result: SightlineResult?, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.subheadline)
            if let result {
                Text("약 \(result.roundedPercent)%")
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .contentTransition(.numericText())
                ProgressView(value: result.ratio)
                    .tint(.primary)
                    .accessibilityHidden(true)
            } else {
                Text("계산 중").font(.title3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func assumptions(_ model: SeatViewModel) -> some View {
        @Bindable var model = model
        return SolidCard {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Text("가시 비율은 눈높이 1.2m(휠체어 사용자)에서 무대 위 출연자 영역의 점들이 가려지지 않고 보이는 비율입니다.")
                        .font(.subheadline)
                    Divider()
                    if let note = model.config?.stage?.note?.text(), !note.isEmpty {
                        Label { Text(verbatim: note).font(.subheadline) } icon: { Image(systemName: "music.mic") }
                    }
                    if model.config?.stage?.verified != true { InfoBadge(kind: .needsCheck, title: "무대 위치는 가정값") }
                    Divider()
                    Stepper(value: $model.frontRow.distance, in: 0.5...4.0, step: 0.1) {
                        Text("앞줄까지 거리 \(model.frontRow.distance.formatted(.number.precision(.fractionLength(1))))m")
                    }
                    .frame(minHeight: 44)
                    Stepper(value: $model.frontRow.drop, in: 0.0...1.5, step: 0.05) {
                        Text("앞줄 바닥이 낮은 정도 \(model.frontRow.drop.formatted(.number.precision(.fractionLength(2))))m")
                    }
                    .frame(minHeight: 44)
                    if model.frontRowIsMeasured {
                        InfoBadge(kind: .estimate, title: "3D 모델에서 측정한 초기값")
                    } else {
                        InfoBadge(kind: .needsCheck, title: "앞줄 배치는 가정값")
                    }
                    Divider()
                    Toggle(isOn: $model.includeStructure) {
                        Text("공연장 구조물에 의한 가림 반영")
                    }
                    .frame(minHeight: 44)
                    if let note = model.config?.modelNote?.text(), !note.isEmpty {
                        Text(verbatim: note).font(.footnote).foregroundStyle(Color.subtleText)
                    }
                    Text("3D 모델 출처: 한국체육산업개발(주) 올림픽공원 공연장 실감형 콘텐츠(공공데이터포털 15127487). 앱에 넣기 위해 형상을 단순화했습니다.")
                        .font(.footnote)
                        .foregroundStyle(Color.subtleText)
                }
                .padding(.top, 8)
            } label: {
                Label("계산에 쓴 값과 가정", systemImage: "info.circle").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .accessibilityIdentifier("seatView.assumptions")
        }
    }
}
