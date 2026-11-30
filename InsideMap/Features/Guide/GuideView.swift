import SwiftUI

/// 처음 실행할 때 보여 주는 앱 소개. 글은 한 장에 제목 한 줄과 설명 한 줄만 둔다.
struct GuideView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 설정에서 다시 볼 때는 이동 유형 선택을 건너뛴다.
    var isReplay = false
    @State private var page = 0
    @State private var choice: MobilityType?

    private struct Page: Identifiable {
        var id: Int
        var symbols: [String]
        var title: LocalizedStringKey
        var message: LocalizedStringKey
    }

    private let pages: [Page] = [
        Page(id: 0, symbols: ["door.left.hand.open", "arrow.right", "figure.roll"],
             title: "문 안쪽까지 안내합니다", message: "출입문에서 내 자리까지, 예매 전에 미리 봅니다."),
        Page(id: 1, symbols: ["eye", "cube.transparent"],
             title: "내 자리에서 무대가 보일까요?", message: "휠체어석 눈높이에서 본 3D 시야를 보여 줍니다."),
        Page(id: 2, symbols: ["figure.stairs", "xmark", "toilet", "figure.walk.departure"],
             title: "계단 없는 길을 찾습니다", message: "화장실, 엘리베이터, 대피로까지 한 번에."),
        Page(id: 3, symbols: ["checkmark.seal.fill", "exclamationmark.triangle.fill", "sparkles"],
             title: "확인된 것만 말합니다", message: "모르는 것은 \"현장 확인 필요\"로 표시합니다. AI도 지어내지 않습니다."),
    ]

    private var lastPage: Int { isReplay ? pages.count - 1 : pages.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < lastPage {
                    Button {
                        withAnimation(reduceMotion ? nil : .default) { page = lastPage }
                    } label: {
                        Text("건너뛰기").font(.body.weight(.semibold)).frame(minWidth: 64, minHeight: 44)
                    }
                    .accessibilityIdentifier("guide.skip")
                }
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 44)

            TabView(selection: $page) {
                ForEach(pages) { item in
                    pageView(item).tag(item.id)
                }
                if !isReplay {
                    mobilityPage.tag(pages.count)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            pageDots
                .padding(.bottom, 8)

            BottomActionBar {
                PrimaryActionButton(title: page < lastPage ? "다음" : (isReplay ? "닫기" : "시작하기"),
                                    systemImage: page < lastPage ? "arrow.right" : "checkmark", hint: nil) {
                    advance()
                }
                .accessibilityIdentifier(page < lastPage ? "guide.next" : "guide.start")
            }
        }
        .background(Color(.systemGroupedBackground))
        .sensoryFeedback(.selection, trigger: page)
    }

    private func advance() {
        if page < lastPage {
            withAnimation(reduceMotion ? nil : .default) { page += 1 }
        } else {
            if !isReplay {
                environment.mobility = choice ?? environment.mobility
                environment.hasChosenMobility = true
            }
            dismiss()
        }
    }

    private func pageView(_ item: Page) -> some View {
        // 글자가 아주 커져도 잘리지 않도록 스크롤 안에 두고, 여유가 있으면 세로 가운데에 놓는다.
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 28) {
                    HStack(spacing: 18) {
                        ForEach(Array(item.symbols.enumerated()), id: \.offset) { index, symbol in
                            Image(systemName: symbol)
                                .font(.system(size: isConnector(symbol) ? 28 : 52, weight: .semibold))
                                .foregroundStyle(isConnector(symbol) ? Color.subtleText : tone(for: symbol, index: index))
                                .frame(minWidth: isConnector(symbol) ? 28 : 64)
                        }
                    }
                    .padding(.vertical, 36)
                    .padding(.horizontal, 28)
                    .glassSurface(cornerRadius: 36)
                    .accessibilityHidden(true)
                    VStack(spacing: 12) {
                        Text(item.title)
                            .font(.title.weight(.bold))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.message)
                            .font(.title3)
                            .foregroundStyle(Color.subtleText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 28)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(Text("\(lastPage + 1)쪽 가운데 \(item.id + 1)쪽"))
                    .accessibilityIdentifier("guide.page.\(item.id)")
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
        }
    }

    private func isConnector(_ symbol: String) -> Bool { symbol == "arrow.right" || symbol == "xmark" }

    private func tone(for symbol: String, index: Int) -> Color {
        switch symbol {
        case "checkmark.seal.fill": return StatusTone.ok.color
        case "exclamationmark.triangle.fill": return StatusTone.warning.color
        case "figure.stairs": return StatusTone.danger.color
        default: return Color.accentColor
        }
    }

    private var mobilityPage: some View {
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
    }

    /// 쪽 표시 점. 장식이므로 접근성 요소에서 빼고, 쪽 정보는 각 장의 접근성 값으로 전달한다.
    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(0...lastPage, id: \.self) { index in
                Capsule()
                    .fill(index == page ? Color.primary : Color.primary.opacity(0.25))
                    .frame(width: index == page ? 22 : 8, height: 8)
            }
        }
        .accessibilityHidden(true)
    }
}
