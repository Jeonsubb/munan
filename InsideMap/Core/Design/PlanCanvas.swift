import SwiftUI
import UIKit

/// 평면도 위에 표시할 지점.
struct PlanMarker: Identifiable, Hashable {
    var id: String
    var point: PlanPoint
    var symbol: String
    var label: String
    var tone: StatusTone = .info
    /// 경로 순서 번호(있으면 기호 대신 숫자를 그린다)
    var order: Int?
    var highlighted = false
}

/// 층별 평면도와 그 위의 지점·경로. 확대와 축소는 손가락 동작 없이 버튼으로도 할 수 있다.
/// 평면도는 시각 자료이므로, 같은 내용을 글로 적은 요약(`summary`)을 VoiceOver에 함께 제공한다.
struct PlanCanvas: View {
    var imageName: String?
    var aspect: Double
    var markers: [PlanMarker]
    /// 경로를 이루는 좌표 묶음(층이 바뀌면 묶음이 나뉜다)
    var paths: [[PlanPoint]] = []
    var summary: String
    /// 평면도 이미지에서 건물이 차지하는 부분이 작을 때 처음부터 확대해서 보여 준다.
    var initialZoom: CGFloat = 2
    @State private var zoom: CGFloat?
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            GeometryReader { proxy in
                let baseWidth = proxy.size.width
                let baseHeight = baseWidth / max(aspect, 0.1)
                let zoom = zoom ?? initialZoom
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    ZStack(alignment: .topLeading) {
                        planImage
                            .frame(width: baseWidth * zoom, height: baseHeight * zoom)
                        routeShape(width: baseWidth * zoom, height: baseHeight * zoom)
                        ForEach(markers) { marker in
                            MarkerView(marker: marker)
                                .position(x: marker.point.x * baseWidth * zoom, y: marker.point.y * baseHeight * zoom)
                        }
                    }
                    .frame(width: baseWidth * zoom, height: baseHeight * zoom)
                }
                .defaultScrollAnchor(.center)
                .frame(width: proxy.size.width, height: min(baseHeight, proxy.size.height))
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(contrast == .increased ? 0.7 : 0.25), lineWidth: 1))
            }
            .aspectRatio(max(aspect, 0.1), contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("평면도"))
            .accessibilityValue(Text(verbatim: summary))
            .accessibilityAddTraits(.isImage)

            HStack(spacing: 10) {
                Button { zoom = max(1, (zoom ?? initialZoom) - 0.5) } label: {
                    Image(systemName: "minus.magnifyingglass").frame(width: 44, height: 44)
                }
                .disabled((zoom ?? initialZoom) <= 1)
                .accessibilityLabel(Text("평면도 축소"))
                Button { zoom = min(5, (zoom ?? initialZoom) + 0.5) } label: {
                    Image(systemName: "plus.magnifyingglass").frame(width: 44, height: 44)
                }
                .disabled((zoom ?? initialZoom) >= 5)
                .accessibilityLabel(Text("평면도 확대"))
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var planImage: some View {
        if let imageName, let image = UIImage(named: imageName) {
            Image(uiImage: image).resizable().interpolation(.high)
        } else {
            ZStack {
                Color(white: 0.96)
                Text("이 층의 평면도 이미지가 없습니다.").font(.subheadline).foregroundStyle(Color.black.opacity(0.7))
            }
        }
    }

    private func routeShape(width: CGFloat, height: CGFloat) -> some View {
        Path { path in
            for segment in paths where segment.count > 1 {
                path.move(to: CGPoint(x: segment[0].x * width, y: segment[0].y * height))
                for point in segment.dropFirst() {
                    path.addLine(to: CGPoint(x: point.x * width, y: point.y * height))
                }
            }
        }
        // 흰 테두리 위에 짙은 선을 겹쳐 그려 평면도 선과 구분되게 한다.
        .stroke(Color.white, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
        .overlay(
            Path { path in
                for segment in paths where segment.count > 1 {
                    path.move(to: CGPoint(x: segment[0].x * width, y: segment[0].y * height))
                    for point in segment.dropFirst() {
                        path.addLine(to: CGPoint(x: point.x * width, y: point.y * height))
                    }
                }
            }
            .stroke(Color(red: 0.04, green: 0.31, blue: 0.61), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [12, 6]))
        )
        .allowsHitTesting(false)
    }
}

private struct MarkerView: View {
    var marker: PlanMarker

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: marker.highlighted ? 30 : 20, height: marker.highlighted ? 30 : 20)
            Circle()
                .strokeBorder(Color.black, lineWidth: marker.highlighted ? 3 : 1.5)
                .frame(width: marker.highlighted ? 30 : 20, height: marker.highlighted ? 30 : 20)
            if let order = marker.order {
                Text("\(order)").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(Color.black)
            } else {
                Image(systemName: marker.symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(Color.black)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
        .accessibilityHidden(true)
    }
}
