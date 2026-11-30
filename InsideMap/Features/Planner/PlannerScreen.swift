import PDFKit
import SwiftUI
import UIKit

/// 휠체어석 한 곳의 시야 점수.
struct ViewpointScore: Identifiable, Hashable {
    var viewpoint: SceneConfig.Viewpoint
    var seated: SightlineResult
    var standing: SightlineResult
    /// 관람 위치에서 무대 중심까지의 수평 거리(미터)
    var distanceM: Double

    var id: String { viewpoint.id }

    func passes(threshold: Double) -> Bool { seated.ratio >= threshold }
}

@MainActor
@Observable
final class PlannerViewModel {
    let venue: Venue
    let config: SceneConfig?
    let controller: VenueSceneController?
    var objects: [PlannerObject] = []
    var selectedID: String?
    /// 기준 미달로 경고하는 가시 비율. 법정 기준이 아니라 기획자가 정하는 내부 기준이다.
    var threshold = SightlineCalculator.defaultWarningThreshold
    var previewViewpointID: String?
    private(set) var scores: [ViewpointScore] = []
    private var counter = 0

    init(venue: Venue, config: SceneConfig?) {
        self.venue = venue
        self.config = config
        if let file = config?.modelFile {
            controller = VenueSceneController(modelFile: file, hiddenNodes: config?.hiddenNodes ?? [])
        } else {
            controller = nil
        }
        if let preset = config?.stage {
            // 처음에는 아무것도 선택하지 않는다. 선택된 물체만 끌어서 옮길 수 있으므로, 화면을 스크롤하다가 무대를 잘못 옮기는 일을 막는다.
            objects = [PlannerObject.stage(from: preset)]
        }
        previewViewpointID = wheelchairViewpoints.first?.id
        recompute()
    }

    var wheelchairViewpoints: [SceneConfig.Viewpoint] { (config?.viewpoints ?? []).filter(\.isWheelchair) }
    var isAvailable: Bool { config?.stage != nil && !wheelchairViewpoints.isEmpty }
    var stage: PlannerObject? { objects.first { $0.kind == .stage } }
    var others: [PlannerObject] { objects.filter { $0.kind != .stage } }
    var selected: PlannerObject? { objects.first { $0.id == selectedID } }
    var failing: [ViewpointScore] { scores.filter { !$0.passes(threshold: threshold) } }

    func recompute() {
        guard let stage else { scores = []; return }
        let target = stage.stageTarget
        let boxes = others.map(\.occluder)
        scores = wheelchairViewpoints.map { viewpoint in
            let floor = viewpoint.floorPoint
            let eye = SightlineCalculator.eye(atFloor: floor)
            var frontRow = FrontRowConfig()
            if let distance = viewpoint.frontRowDistanceM { frontRow.distance = distance }
            if let drop = viewpoint.frontRowDropM { frontRow.drop = drop }
            let wall = SightlineCalculator.standingAudience(viewerFloor: floor, stageCenter: target.floorCenter, config: frontRow)
            let dx = floor.x - target.floorCenter.x, dz = floor.z - target.floorCenter.z
            return ViewpointScore(viewpoint: viewpoint,
                                  seated: SightlineCalculator.visibility(eye: eye, target: target, occluders: boxes),
                                  standing: SightlineCalculator.visibility(eye: eye, target: target, occluders: boxes + [wall]),
                                  distanceM: (dx * dx + dz * dz).squareRoot())
        }
        refreshScene(animated: false)
    }

    func refreshScene(animated: Bool) {
        guard let controller, let stage else { return }
        let markers = wheelchairViewpoints.map { (point: $0.floorPoint, highlighted: $0.id == previewViewpointID) }
        controller.update(stage: stage, others: others, standing: nil, markers: markers)
        if let viewpoint = wheelchairViewpoints.first(where: { $0.id == previewViewpointID }) {
            let target = stage.stageTarget
            controller.setViewerCamera(eye: SightlineCalculator.eye(atFloor: viewpoint.floorPoint),
                                       lookAt: Vec3(target.floorCenter.x, target.floorCenter.y + target.platformHeight + 1, target.floorCenter.z),
                                       animated: animated)
        }
    }

    func update(_ id: String, _ change: (inout PlannerObject) -> Void) {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return }
        change(&objects[index])
        objects[index].width = min(max(objects[index].width, 1), 80)
        objects[index].depth = min(max(objects[index].depth, 0.5), 60)
        objects[index].height = min(max(objects[index].height, 0.2), 20)
        recompute()
    }

    func add(_ kind: PlannerObject.Kind) {
        guard let stage, kind != .stage else { return }
        counter += 1
        let c = cos(stage.yaw), s = sin(stage.yaw)
        var object: PlannerObject
        switch kind {
        case .screen:
            // 무대 옆에 세우는 스크린 구조물
            let side: Double = others.filter { $0.kind == .screen }.count.isMultiple(of: 2) ? 1 : -1
            let u = side * (stage.width / 2 + 4)
            object = PlannerObject(id: "screen-\(counter)", kind: .screen, x: stage.x + u * c, z: stage.z - u * s,
                                   floorY: stage.floorY, yawDeg: stage.yawDeg, width: 6, depth: 1, height: 8)
        default:
            // 객석 쪽으로 무대에서 20m 떨어진 곳에 두는 콘솔 부스. 무대의 +z 방향을 객석 쪽으로 본다.
            let w = stage.depth / 2 + 20
            object = PlannerObject(id: "console-\(counter)", kind: .console, x: stage.x + w * s, z: stage.z + w * c,
                                   floorY: stage.floorY, yawDeg: stage.yawDeg, width: 6, depth: 4, height: 2.5)
        }
        object.x = (object.x * 2).rounded() / 2
        object.z = (object.z * 2).rounded() / 2
        objects.append(object)
        selectedID = object.id
        recompute()
    }

    func removeSelected() {
        guard let selected, selected.kind != .stage else { return }
        objects.removeAll { $0.id == selected.id }
        selectedID = nil
        recompute()
    }

    func name(of object: PlannerObject) -> String {
        let base = String(localized: object.kind.title)
        guard object.kind != .stage else { return base }
        let same = objects.filter { $0.kind == object.kind }
        let index = (same.firstIndex(where: { $0.id == object.id }) ?? 0) + 1
        return "\(base) \(index)"
    }

    var summary: String {
        guard !scores.isEmpty else { return String(localized: "시야 점수를 계산할 휠체어석 데이터가 없습니다.") }
        let percent = Int((threshold * 100).rounded())
        if failing.isEmpty {
            return String(localized: "휠체어석 \(scores.count)곳 모두 기준 \(percent)% 이상입니다.")
        }
        return String(localized: "휠체어석 \(scores.count)곳 가운데 \(failing.count)곳이 기준 \(percent)%에 못 미칩니다.")
    }
}

struct PlannerScreen: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var venue: Venue
    @State private var model: PlannerViewModel?
    @State private var exported: ExportedPDF?

    var body: some View {
        Group {
            if let model {
                if model.isAvailable { content(model) } else { unavailable }
            } else {
                ProgressView("배치 화면을 준비하는 중입니다.")
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("기획사 모드")
        .navigationBarTitleDisplayMode(.inline)
        .task { if model == nil { model = PlannerViewModel(venue: venue, config: environment.venues.scene(for: venue.id)) } }
        .sheet(item: $exported) { PDFPreviewSheet(export: $0) }
    }

    private var unavailable: some View {
        EmptyNotice(systemImage: "square.3.layers.3d.slash", title: "휠체어석 위치 데이터 없음",
                    message: "이 공연장은 시야 점수를 계산할 수 없습니다.")
            .padding(20)
            .accessibilityIdentifier("planner.unavailable")
    }

    private func content(_ model: PlannerViewModel) -> some View {
        @Bindable var model = model
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summaryCard(model)
                PlannerMap(model: model)
                objectPicker(model)
                if let selected = model.selected {
                    ObjectEditor(model: model, object: selected)
                } else {
                    Label("배치도에서 물체를 눌러 옮기세요", systemImage: "hand.draw")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.subtleText)
                }
                scoreList(model)
                preview(model)
                SolidCard {
                    HStack {
                        Stepper(value: $model.threshold, in: 0.1...0.9, step: 0.05) {
                            Text("경고 기준 \(Int((model.threshold * 100).rounded()))%")
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("planner.threshold")
                        InfoButton(title: "계산 방법과 한계", lines: [
                            String(localized: "이 기준은 법정 기준이 아니라 기획자가 정하는 내부 기준입니다."),
                            String(localized: "계산은 배치한 물체와 앞줄 관객만 가림 요소로 보며, 조명·음향 장비와 공연장 구조물은 반영하지 않습니다."),
                            String(localized: "휠체어석 위치는 공식 좌석 배치도와 3D 모델을 대조해 추정한 값이며 현장 확인이 필요합니다."),
                        ])
                    }
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                PrimaryActionButton(title: "PDF로 내보내기", systemImage: "square.and.arrow.up",
                                    hint: "배치와 휠체어석별 시야 점수를 PDF 문서로 만듭니다.") {
                    exported = PlannerReport.export(model: model)
                }
                .accessibilityIdentifier("planner.export")
            }
        }
        .sensoryFeedback(.warning, trigger: model.failing.count)
        .onChange(of: model.previewViewpointID) { model.refreshScene(animated: !reduceMotion) }
    }

    private func summaryCard(_ model: PlannerViewModel) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(verbatim: model.summary).font(.headline)
                } icon: {
                    Image(systemName: model.failing.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.failing.isEmpty ? StatusTone.ok.color : StatusTone.danger.color)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("planner.summary")
    }

    private func objectPicker(_ model: PlannerViewModel) -> some View {
        @Bindable var model = model
        return SolidCard {
            VStack(alignment: .leading, spacing: 10) {
                PickerRow(title: "편집할 물체", systemImage: "hand.tap",
                          value: model.selected.map { model.name(of: $0) } ?? String(localized: "선택 안 함"), identifier: "planner.objectPicker") {
                    Picker("편집할 물체", selection: $model.selectedID) {
                        Text("선택 안 함").tag(String?.none)
                        ForEach(model.objects) { object in
                            Text(verbatim: model.name(of: object)).tag(String?.some(object.id))
                        }
                    }
                }
                AdaptiveStack(spacing: 10) {
                    Button { model.add(.screen) } label: {
                        Label("스크린 추가", systemImage: "plus.rectangle.on.rectangle").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("planner.addScreen")
                    Button { model.add(.console) } label: {
                        Label("콘솔 부스 추가", systemImage: "plus.square.on.square").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("planner.addConsole")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func scoreList(_ model: PlannerViewModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "휠체어석별 시야")
            ForEach(model.scores) { score in
                Button {
                    model.previewViewpointID = score.viewpoint.id
                } label: {
                    ScoreRow(score: score, threshold: model.threshold, isSelected: model.previewViewpointID == score.viewpoint.id)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.previewViewpointID == score.viewpoint.id ? .isSelected : [])
                .accessibilityIdentifier("planner.score.\(score.viewpoint.id)")
            }
        }
    }

    @ViewBuilder
    private func preview(_ model: PlannerViewModel) -> some View {
        if let controller = model.controller, let score = model.scores.first(where: { $0.viewpoint.id == model.previewViewpointID }) {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "선택한 자리에서 본 모습")
                VenueSceneView(controller: controller)
                    .aspectRatio(4.0 / 3.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("\(score.viewpoint.name.text())에서 본 3D 화면"))
                    .accessibilityValue(Text("무대가 약 \(score.seated.roundedPercent)% 보임, 앞줄 관객 기립 시 약 \(score.standing.roundedPercent)%"))
                    .accessibilityIdentifier("planner.preview")
            }
        }
    }
}

private struct ScoreRow: View {
    var score: ViewpointScore
    var threshold: Double
    var isSelected: Bool

    var body: some View {
        let passes = score.passes(threshold: threshold)
        SolidCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                AdaptiveStack(spacing: 8, verticalAlignment: .firstTextBaseline) {
                    Text(verbatim: score.viewpoint.name.text()).font(.headline)
                    Spacer(minLength: 8)
                    Label {
                        Text(passes ? "기준 충족" : "기준 미달").font(.subheadline.weight(.bold))
                    } icon: {
                        Image(systemName: passes ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(passes ? StatusTone.ok.color : StatusTone.danger.color)
                    }
                }
                FlowLayout(spacing: 14) {
                    Label { Text("\(score.seated.roundedPercent)%") } icon: { Image(systemName: "figure.seated.side.right") }
                        .accessibilityLabel(Text("무대 약 \(score.seated.roundedPercent)% 보임"))
                    Label { Text("\(score.standing.roundedPercent)%") } icon: { Image(systemName: "figure.stand") }
                        .accessibilityLabel(Text("앞줄 관객 기립 시 약 \(score.standing.roundedPercent)%"))
                    Label { Text("\(Int(score.distanceM.rounded()))m") } icon: { Image(systemName: "ruler") }
                        .accessibilityLabel(Text("무대 중심까지 약 \(Int(score.distanceM.rounded()))m"))
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.accentColor, lineWidth: isSelected ? 2.5 : 0))
        .accessibilityElement(children: .combine)
        .accessibilityHint("이 자리에서 본 3D 화면을 보여 줍니다.")
    }
}

/// 선택한 물체의 위치, 방향, 크기 편집. 끌어서 옮기는 동작 없이 버튼만으로 조작할 수 있다.
private struct ObjectEditor: View {
    var model: PlannerViewModel
    var object: PlannerObject

    var body: some View {
        SolidCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label { Text(verbatim: model.name(of: object)).font(.headline) } icon: { Image(systemName: object.kind.symbolName) }
                    Spacer()
                    if object.kind != .stage {
                        Button(role: .destructive) { model.removeSelected() } label: {
                            Label("삭제", systemImage: "trash").frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("planner.remove")
                    }
                }
                stepper("가로 위치(X)", value: object.x, unit: "m", step: 2, id: "x") { $0.x += $1 }
                stepper("세로 위치(Z)", value: object.z, unit: "m", step: 2, id: "z") { $0.z += $1 }
                stepper("방향", value: object.yawDeg, unit: "°", step: 15, id: "yaw") { object, delta in
                    object.yawDeg = (object.yawDeg + delta).truncatingRemainder(dividingBy: 360)
                }
                stepper("가로 폭", value: object.width, unit: "m", step: 1, id: "width") { $0.width += $1 }
                stepper("깊이", value: object.depth, unit: "m", step: 0.5, id: "depth") { $0.depth += $1 }
                stepper("높이", value: object.height, unit: "m", step: 0.5, id: "height") { $0.height += $1 }
            }
        }
        .sensoryFeedback(.selection, trigger: object)
    }

    private func stepper(_ title: LocalizedStringKey, value: Double, unit: String, step: Double, id: String,
                         apply: @escaping (inout PlannerObject, Double) -> Void) -> some View {
        Stepper {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                Text(verbatim: "\(value.formatted(.number.precision(.fractionLength(0...1))))\(unit)")
                    .font(.body.monospacedDigit().weight(.semibold))
            }
        } onIncrement: {
            model.update(object.id) { apply(&$0, step) }
        } onDecrement: {
            model.update(object.id) { apply(&$0, -step) }
        }
        .frame(minHeight: 44)
        .accessibilityValue(Text(verbatim: "\(value.formatted(.number.precision(.fractionLength(0...1))))\(unit)"))
        .accessibilityIdentifier("planner.stepper.\(id)")
    }
}

/// 위에서 본 배치도. 물체를 끌어서 옮길 수 있고, 같은 조작을 아래 편집 버튼으로도 할 수 있다.
struct PlannerMap: View {
    var model: PlannerViewModel
    var interactive = true
    @State private var dragOrigin: (x: Double, z: Double)?

    private var top: SceneConfig.TopView? { model.config?.topView }

    var body: some View {
        let aspect = top.map { $0.widthPx / max($0.heightPx, 1) } ?? 1
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                if let top, let image = UIImage(named: top.image) {
                    Image(uiImage: image).resizable()
                } else {
                    Color(white: 0.95)
                }
                ForEach(model.objects) { object in
                    objectShape(object, size: size)
                }
                ForEach(model.scores) { score in
                    viewpointDot(score, size: size)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .aspectRatio(aspect, contentMode: .fit)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.3), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("배치도"))
        .accessibilityValue(Text(verbatim: mapSummary))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("planner.map")
    }

    private var mapSummary: String {
        let parts = model.objects.map { object in
            String(localized: "\(model.name(of: object)) 위치 X \(Int(object.x.rounded()))미터, Z \(Int(object.z.rounded()))미터")
        }
        return parts.joined(separator: ". ") + ". " + model.summary
    }

    private func metersPerPoint(_ size: CGSize) -> Double {
        guard let top else { return 0.1 }
        return (top.widthPx / top.pixelsPerMeter) / Double(max(size.width, 1))
    }

    private func point(x: Double, z: Double, size: CGSize) -> CGPoint {
        let scale = 1 / metersPerPoint(size)
        return CGPoint(x: Double(size.width) / 2 + x * scale, y: Double(size.height) / 2 + z * scale)
    }

    /// 물체 하나. 선택된 물체만 끌어서 옮길 수 있고, 다른 물체는 누르면 선택된다.
    /// 끌기 동작을 배치도 전체가 아니라 물체에만 붙여서, 배치도 위에서 화면을 스크롤해도 물체가 움직이지 않게 한다.
    private func objectShape(_ object: PlannerObject, size: CGSize) -> some View {
        let scale = 1 / metersPerPoint(size)
        let selected = object.id == model.selectedID
        let fill: Color = object.kind == .stage ? Color(red: 0.10, green: 0.12, blue: 0.20)
            : (object.kind == .screen ? Color(red: 0.15, green: 0.35, blue: 0.75) : Color(red: 0.35, green: 0.20, blue: 0.55))
        let width = max(object.width * scale, 10), height = max(object.depth * scale, 10)
        return Rectangle()
            .fill(fill.opacity(0.88))
            .overlay(Rectangle().strokeBorder(selected ? Color.yellow : Color.white, lineWidth: selected ? 3 : 1.5))
            .overlay(Image(systemName: object.kind.symbolName).font(.system(size: 11, weight: .bold)).foregroundStyle(.white))
            .frame(width: width, height: height)
            .rotationEffect(.degrees(-object.yawDeg))
            // 작은 물체도 손가락으로 잡을 수 있도록 터치 영역을 44pt 이상으로 넓힌다.
            .frame(width: max(width, 48), height: max(height, 48))
            .contentShape(Rectangle())
            .onTapGesture { if interactive { model.selectedID = object.id } }
            .gesture(interactive && selected ? drag(size: size) : nil)
            .position(point(x: object.x, z: object.z, size: size))
    }

    private func viewpointDot(_ score: ViewpointScore, size: CGSize) -> some View {
        let passes = score.passes(threshold: model.threshold)
        let floor = score.viewpoint.floorPoint
        return ZStack {
            Circle().fill(Color.white).frame(width: 30, height: 30)
            Circle().strokeBorder(Color.black, lineWidth: passes ? 1.5 : 3).frame(width: 30, height: 30)
            // 색이 아니라 기호 모양으로 충족과 미달을 구분한다.
            Image(systemName: passes ? "checkmark" : "exclamationmark")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(Color.black)
        }
        .position(point(x: floor.x, z: floor.z, size: size))
    }

    private func drag(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard let selected = model.selected else { return }
                if dragOrigin == nil { dragOrigin = (selected.x, selected.z) }
                guard let origin = dragOrigin else { return }
                let scale = metersPerPoint(size)
                let x = ((origin.x + Double(value.translation.width) * scale) * 2).rounded() / 2
                let z = ((origin.z + Double(value.translation.height) * scale) * 2).rounded() / 2
                if x != selected.x || z != selected.z {
                    model.update(selected.id) { $0.x = x; $0.z = z }
                }
            }
            .onEnded { _ in dragOrigin = nil }
    }
}

// MARK: - PDF

struct ExportedPDF: Identifiable {
    var id = UUID()
    var url: URL
    var data: Data
}

@MainActor
enum PlannerReport {
    static func export(model: PlannerViewModel) -> ExportedPDF? {
        let renderer = ImageRenderer(content: PlannerMap(model: model, interactive: false).frame(width: 480))
        renderer.scale = 2
        let map = renderer.uiImage
        let data = makePDF(model: model, map: map)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wheelchair-sightline-\(model.venue.id).pdf")
        do {
            try data.write(to: url, options: .atomic)
            return ExportedPDF(url: url, data: data)
        } catch {
            return nil
        }
    }

    static func makePDF(model: PlannerViewModel, map: UIImage?) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842) // A4
        let margin: CGFloat = 40
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: String(localized: "휠체어석 시야 점수 보고서"),
                               kCGPDFContextCreator as String: "문 안쪽 지도"]
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: format)
        return renderer.pdfData { context in
            context.beginPage()
            var y = margin
            func draw(_ text: String, font: UIFont, color: UIColor = .black, spacing: CGFloat = 6) {
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let bounds = (text as NSString).boundingRect(with: CGSize(width: page.width - margin * 2, height: .greatestFiniteMagnitude),
                                                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil)
                if y + bounds.height > page.height - margin {
                    context.beginPage()
                    y = margin
                }
                (text as NSString).draw(in: CGRect(x: margin, y: y, width: page.width - margin * 2, height: bounds.height + 2), withAttributes: attributes)
                y += bounds.height + spacing
            }
            let title = UIFont.systemFont(ofSize: 20, weight: .bold)
            let heading = UIFont.systemFont(ofSize: 14, weight: .semibold)
            let body = UIFont.systemFont(ofSize: 11)
            let small = UIFont.systemFont(ofSize: 9)
            let percent = Int((model.threshold * 100).rounded())

            draw(String(localized: "휠체어석 시야 점수 보고서"), font: title, spacing: 4)
            draw("\(model.venue.name.text()) · \(Date().formatted(date: .long, time: .shortened))", font: body, color: .darkGray, spacing: 12)
            draw(model.summary, font: heading, spacing: 12)

            if let map {
                let width = page.width - margin * 2
                let height = min(width * map.size.height / max(map.size.width, 1), 330)
                let drawWidth = height * map.size.width / max(map.size.height, 1)
                map.draw(in: CGRect(x: margin, y: y, width: drawWidth, height: height))
                y += height + 12
            }

            draw(String(localized: "배치한 물체"), font: heading)
            for object in model.objects {
                draw(String(localized: "· \(model.name(of: object)): 위치 X \(object.x.formatted())m, Z \(object.z.formatted())m, 방향 \(object.yawDeg.formatted())°, 크기 \(object.width.formatted())×\(object.depth.formatted())×\(object.height.formatted())m (가로×깊이×높이)"),
                     font: body, spacing: 3)
            }
            y += 8
            draw(String(localized: "휠체어석별 시야 점수 (경고 기준 \(percent)% 미만)"), font: heading)
            for score in model.scores {
                let verdict = score.passes(threshold: model.threshold) ? String(localized: "기준 충족") : String(localized: "기준 미달")
                draw(String(localized: "· \(score.viewpoint.name.text()): 무대 약 \(score.seated.roundedPercent)% 보임, 앞줄 관객 기립 시 약 \(score.standing.roundedPercent)%, 무대 중심까지 약 \(Int(score.distanceM.rounded()))m [\(verdict)]"),
                     font: body, spacing: 3)
            }
            y += 10
            draw(String(localized: "계산 방법과 한계"), font: heading)
            draw(String(localized: "눈높이 1.2m에서 무대 위 출연자 영역(무대 단 위 2m)의 표본 점 180개가 가려지지 않고 보이는 비율입니다. 가림 요소는 배치한 스크린과 콘솔 부스, 무대 단, 앞줄에 기립한 키 1.7m의 관객입니다. 조명·음향 장비와 공연장 구조물은 반영하지 않습니다."),
                 font: small, color: .darkGray, spacing: 4)
            draw(String(localized: "휠체어석 위치는 공식 좌석 배치도와 3D 모델을 대조해 추정한 값이며 현장 확인이 필요합니다. 경고 기준은 법정 기준이 아닙니다."),
                 font: small, color: .darkGray, spacing: 4)
            draw(String(localized: "3D 모델 출처: 한국체육산업개발(주) 올림픽공원 공연장 실감형 콘텐츠(공공데이터포털 15127487)"), font: small, color: .darkGray)
        }
    }
}

struct PDFPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    var export: ExportedPDF

    var body: some View {
        NavigationStack {
            PDFKitView(data: export.data)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("PDF 미리보기")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("닫기") { dismiss() }.accessibilityIdentifier("pdf.close")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: export.url) { Label("공유", systemImage: "square.and.arrow.up") }
                    }
                }
        }
    }
}

private struct PDFKitView: UIViewRepresentable {
    var data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(data: data)
        view.accessibilityIdentifier = "pdf.view"
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}
