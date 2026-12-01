import SwiftUI
import UIKit

// MARK: - 색

/// 상태를 나타내는 색. 라이트/다크와 대비 증가 설정마다 배경 대비 4.5:1 이상이 되도록 고른 값이다.
/// 색은 보조 수단이며, 상태는 항상 아이콘과 글자로 함께 전달한다.
enum StatusTone: Sendable {
    case ok, warning, danger, info, neutral

    var color: Color {
        switch self {
        case .ok: return Self.dynamic(light: 0x0B6B2E, dark: 0x6FE09B, lightHC: 0x064D20, darkHC: 0x9DF0BD)
        case .warning: return Self.dynamic(light: 0x8A4B00, dark: 0xFFB84D, lightHC: 0x663600, darkHC: 0xFFD08A)
        case .danger: return Self.dynamic(light: 0xA1151A, dark: 0xFF8F89, lightHC: 0x7A0D11, darkHC: 0xFFB3AE)
        case .info: return Self.dynamic(light: 0x0B4F9C, dark: 0x82BBFF, lightHC: 0x083A73, darkHC: 0xADD2FF)
        case .neutral: return Color.subtleText
        }
    }

    private static func dynamic(light: UInt32, dark: UInt32, lightHC: UInt32, darkHC: UInt32) -> Color {
        Color(UIColor { traits in
            let highContrast = traits.accessibilityContrast == .high
            let hex: UInt32
            if traits.userInterfaceStyle == .dark { hex = highContrast ? darkHC : dark } else { hex = highContrast ? lightHC : light }
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension Color {
    /// 보조 설명 글자색. 시스템의 secondaryLabel은 작은 글씨에서 대비가 4.5:1에 못 미칠 수 있어,
    /// 라이트(흰 배경 대비 약 9:1)와 다크(검은 배경 대비 약 11:1) 모두 WCAG AA를 넘는 값을 쓴다.
    /// 주요 행동 버튼의 바탕색. 흰 글자와의 대비가 라이트·다크 모두 5:1 이상이다.
    static let actionFill = Color(UIColor { traits in
        let highContrast = traits.accessibilityContrast == .high
        if traits.userInterfaceStyle == .dark {
            return highContrast ? UIColor(red: 0.10, green: 0.30, blue: 0.62, alpha: 1) : UIColor(red: 0.14, green: 0.38, blue: 0.74, alpha: 1)
        }
        return highContrast ? UIColor(red: 0.03, green: 0.20, blue: 0.42, alpha: 1) : UIColor(red: 0.04, green: 0.31, blue: 0.61, alpha: 1)
    })

    static let subtleText = Color(UIColor { traits in
        let highContrast = traits.accessibilityContrast == .high
        if traits.userInterfaceStyle == .dark {
            return highContrast ? UIColor(white: 0.92, alpha: 1) : UIColor(white: 0.80, alpha: 1)
        }
        return highContrast ? UIColor(white: 0.15, alpha: 1) : UIColor(white: 0.27, alpha: 1)
    })
}

/// 화면 바탕. 위쪽에 브랜드 색을 옅게 깔아 기본 설정 화면과 구분되게 한다.
struct AppBackground: View {
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [Color.accentColor.opacity(0.20), Color.accentColor.opacity(0.05), .clear],
                           startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
    }
}

enum Brand {
    /// 흰 글자와의 대비가 7:1 이상인 짙은 파랑에서 청록으로 가는 그러데이션.
    static let gradient = LinearGradient(colors: [Color(red: 0.04, green: 0.18, blue: 0.42), Color(red: 0.03, green: 0.36, blue: 0.52)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
}

// MARK: - 접근성 환경

private struct ForceOpaqueSurfacesKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 시연과 UI 테스트에서 "투명도 줄이기"와 같은 효과를 강제로 켜는 값(시뮬레이터는 이 설정을 명령으로 바꿀 수 없다).
    var forceOpaqueSurfaces: Bool {
        get { self[ForceOpaqueSurfacesKey.self] }
        set { self[ForceOpaqueSurfacesKey.self] = newValue }
    }
}

// MARK: - 글래스 표면

/// 카드 배경. iOS 26 이상은 Liquid Glass, iOS 17~18은 Material, 투명도 줄이기나 대비 증가가 켜져 있으면 불투명 배경.
/// 긴 본문 뒤에는 쓰지 않는다(본문에는 `SolidCard`를 쓴다).
struct GlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.forceOpaqueSurfaces) private var forceOpaque
    var cornerRadius: CGFloat = 22
    var interactive = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency || forceOpaque || contrast == .increased {
            content
                .background(Color(.secondarySystemBackground), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.7 : 0.25), lineWidth: contrast == .increased ? 2 : 1))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }
}

extension View {
    func glassSurface(cornerRadius: CGFloat = 22, interactive: Bool = false) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius, interactive: interactive))
    }
}

/// 요약 정보용 글래스 카드.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface()
    }
}

/// 본문 글이 들어가는 불투명 카드.
struct SolidCard<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.6 : 0.06), lineWidth: contrast == .increased ? 1.5 : 0.5))
            .shadow(color: Color.black.opacity(0.07), radius: 10, y: 4)
    }
}

// MARK: - 버튼

/// 화면의 핵심 행동 하나를 담는 하단 버튼. 한 손 조작과 휠체어 거치 상태를 고려해 화면 아래에 둔다.
struct PrimaryActionButton: View {
    var title: LocalizedStringKey
    var systemImage: String
    var hint: LocalizedStringKey?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 32)
                .padding(.vertical, 6)
        }
        .modifier(ProminentStyle())
        .controlSize(.large)
        .accessibilityHint(hint.map { Text($0) } ?? Text(""))
    }
}

private struct ProminentStyle: ViewModifier {
    func body(content: Content) -> some View {
        // 주요 행동 버튼은 글자 대비를 보장하기 위해 불투명한 강조 버튼으로 그린다.
        content.buttonStyle(.borderedProminent)
    }
}

/// 보조 행동 버튼. 터치 영역은 최소 44pt.
struct SecondaryActionButton: View {
    var title: LocalizedStringKey
    var systemImage: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 28)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

/// 화면 아래에 고정되는 행동 영역.
struct BottomActionBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 10) { content }
            .tint(Color.actionFill)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Color(.systemBackground))
            .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - 배지

/// 아이콘과 글자로 상태를 전달하는 배지. 색만으로 구분하지 않는다.
struct InfoBadge: View {
    enum Kind: Hashable {
        case sample, live, cached, verified, needsCheck, stairs, stepFree, confirmed, estimate

        var symbol: String {
            switch self {
            case .sample: return "doc.badge.clock"
            case .live: return "dot.radiowaves.left.and.right"
            case .cached: return "clock.arrow.circlepath"
            case .verified: return "checkmark.seal.fill"
            case .needsCheck: return "exclamationmark.triangle.fill"
            case .stairs: return "figure.stairs"
            case .stepFree: return "figure.roll"
            case .confirmed: return "person.2.badge.plus"
            case .estimate: return "ruler"
            }
        }

        var tone: StatusTone {
            switch self {
            case .sample, .needsCheck, .cached: return .warning
            case .live, .verified, .stepFree, .confirmed: return .ok
            case .stairs: return .danger
            case .estimate: return .info
            }
        }

        var defaultTitle: LocalizedStringKey {
            switch self {
            case .sample: return "샘플 데이터"
            case .live: return "실시간"
            case .cached: return "저장된 데이터"
            case .verified: return "공식 자료 확인"
            case .needsCheck: return "현장 확인 필요"
            case .stairs: return "계단 있음"
            case .stepFree: return "무계단"
            case .confirmed: return "확인됨"
            case .estimate: return "추정"
            }
        }
    }

    var kind: Kind
    var title: LocalizedStringKey?

    var body: some View {
        Label {
            Text(title ?? kind.defaultTitle)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: kind.symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(kind.tone.color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(kind.tone.color, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
    }
}

extension DataOrigin {
    var badgeKind: InfoBadge.Kind {
        switch self {
        case .live: return .live
        case .cache: return .cached
        case .sample: return .sample
        }
    }
}

/// 데이터 출처 표기. 화면에는 샘플·실시간 배지만 두고, 데이터 이름과 기준 시각은 "i" 버튼 안에 둔다.
struct DataSourceFooter: View {
    var datasets: [DatasetInfo]
    var origin: DataOrigin
    var fetchedAt: Date?
    var fallbackReason: String?

    private var lines: [String] {
        var result = datasets.map { dataset in
            String(localized: "출처: 한국체육산업개발(주) \(AppLanguage.current == .en ? dataset.nameEn : dataset.nameKo) (공공데이터포털 \(dataset.identifier))")
        }
        if let fetchedAt { result.append(String(localized: "기준 시각: \(fetchedAt.formatted(date: .abbreviated, time: .shortened))")) }
        if let fallbackReason, origin != .live { result.append(fallbackReason) }
        if origin == .sample { result.append(String(localized: "샘플 데이터는 공공데이터포털에서 내려받은 실제 파일을 앱에 넣어 둔 것입니다.")) }
        return result
    }

    var body: some View {
        HStack(spacing: 8) {
            InfoBadge(kind: origin.badgeKind)
            Spacer(minLength: 0)
            InfoButton(title: "데이터 출처", lines: lines)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 레이아웃 보조

/// 글자 크기가 접근성 크기일 때 가로 배치를 세로 배치로 바꾼다.
struct AdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var spacing: CGFloat = 12
    var horizontalAlignment: HorizontalAlignment = .leading
    var verticalAlignment: VerticalAlignment = .center
    @ViewBuilder var content: Content

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: horizontalAlignment, spacing: spacing) { content }
        } else {
            HStack(alignment: verticalAlignment, spacing: spacing) { content }
        }
    }
}

/// 배지처럼 길이가 제각각인 요소를 왼쪽부터 채우고, 넘치면 다음 줄로 넘긴다.
/// 글자가 커져도 요소가 잘리지 않고 줄 수가 늘어난다.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        return arrange(width: width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, frame) in result.frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxWidth: CGFloat = 0
        for subview in subviews {
            // 한 줄 전체 폭을 넘는 요소는 그 폭 안에서 줄바꿈하도록 폭을 제한해 크기를 묻는다.
            var size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if width.isFinite { size.width = min(size.width, width) }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxWidth = max(maxWidth, x - spacing)
        }
        return (CGSize(width: width.isFinite ? width : maxWidth, height: y + rowHeight), frames)
    }
}

/// 이름표와 메뉴형 선택기. 현재 값은 글자가 커지면 여러 줄로 늘어난다(기본 Picker의 이름표는 한 줄 높이에서 잘린다).
struct PickerRow<Content: View>: View {
    var title: LocalizedStringKey
    var systemImage: String
    /// 지금 선택된 값의 이름
    var value: String
    var identifier: String
    @ViewBuilder var picker: Content

    var body: some View {
        AdaptiveStack(spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.subtleText)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            Menu {
                picker
                    .pickerStyle(.inline)
                    .labelsHidden()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: value)
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.bold))
                }
                .frame(minHeight: 44)
            }
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(verbatim: value))
            .accessibilityIdentifier(identifier)
        }
        .frame(minHeight: 44)
    }
}

/// 보통 글자 크기에서는 줄 수를 제한해 화면을 간결하게 하고, 접근성 글자 크기에서는 전체를 보여 준다.
/// 잘린 글도 VoiceOver는 전체를 읽는다.
struct CompactLines: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    var limit: Int

    func body(content: Content) -> some View {
        content.lineLimit(typeSize.isAccessibilitySize ? nil : limit)
    }
}

extension View {
    func compactLines(_ limit: Int) -> some View { modifier(CompactLines(limit: limit)) }
}

/// 긴 설명을 화면에서 빼고 필요할 때만 열어 보게 하는 버튼. 화면에는 "i" 기호만 남는다.
struct InfoButton: View {
    var title: LocalizedStringKey = "자세한 설명"
    /// 열었을 때 보여 줄 문장들
    var lines: [String]
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: "info.circle")
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(Text(title))
        .sheet(isPresented: $isPresented) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(lines.filter { !$0.isEmpty }, id: \.self) { line in
                            Text(verbatim: line).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(20)
                }
                .navigationTitle(Text(title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("닫기") { isPresented = false } }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

/// Form 구역 제목. 시스템 기본 회색보다 대비가 높은 색을 쓴다.
struct FormHeader: View {
    var title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.subtleText)
            .textCase(nil)
    }
}

struct SectionTitle: View {
    var title: LocalizedStringKey
    var subtitle: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.weight(.bold))
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Color.subtleText) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// 값이 비어 있을 때의 안내.
struct EmptyNotice: View {
    var systemImage: String
    var title: LocalizedStringKey
    var message: LocalizedStringKey

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.largeTitle).foregroundStyle(Color.subtleText).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(Color.subtleText).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .accessibilityElement(children: .combine)
    }
}

/// 필터 칩. 선택 상태를 색과 체크 기호, 접근성 특성으로 함께 전달한다.
struct FilterChip: View {
    var title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isSelected { Image(systemName: "checkmark").font(.footnote.weight(.bold)) }
                Text(verbatim: title).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .foregroundStyle(isSelected ? Color(.systemBackground) : Color.primary)
            .background(isSelected ? Color.primary : Color(.tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension PlaceKind {
    var symbolName: String {
        switch self {
        case .gate: return "door.left.hand.open"
        case .emergencyExit: return "figure.walk.departure"
        case .elevator: return "arrow.up.arrow.down.square"
        case .ramp: return "road.lanes"
        case .stairs: return "figure.stairs"
        case .concourse: return "point.topleft.down.to.point.bottomright.curvepath"
        case .seatZone: return "figure.roll"
        case .restroomAccessible: return "toilet"
        case .restroom: return "toilet"
        case .nursingRoom: return "figure.and.child.holdinghands"
        case .wheelchairRental: return "figure.roll"
        case .strollerStorage: return "stroller"
        case .infoDesk: return "info.circle"
        case .firstAid: return "cross.case"
        case .store: return "cart"
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .gate: return "출입문"
        case .emergencyExit: return "피난 출입구"
        case .elevator: return "엘리베이터"
        case .ramp: return "경사로"
        case .stairs: return "계단"
        case .concourse: return "통로"
        case .seatZone: return "좌석 구역"
        case .restroomAccessible: return "장애인 화장실"
        case .restroom: return "화장실"
        case .nursingRoom: return "수유실"
        case .wheelchairRental: return "휠체어 대여"
        case .strollerStorage: return "유아차 보관"
        case .infoDesk: return "안내 데스크"
        case .firstAid: return "의무실"
        case .store: return "매점"
        }
    }
}
