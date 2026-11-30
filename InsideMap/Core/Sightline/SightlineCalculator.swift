import Foundation
import simd

typealias Vec3 = SIMD3<Double>

/// Y축을 중심으로 회전한 직육면체 가림 물체(앞줄 기립 관객, 콘솔 부스, 스크린, 무대 단 등).
struct OccluderBox: Hashable, Sendable {
    /// 직육면체 중심
    var center: Vec3
    /// 가로(x), 높이(y), 깊이(z)
    var size: Vec3
    /// Y축 회전(라디안)
    var yaw: Double

    init(center: Vec3, size: Vec3, yaw: Double = 0) {
        self.center = center
        self.size = size
        self.yaw = yaw
    }

    /// 바닥 중심과 크기로 만든다.
    init(floorCenter: Vec3, width: Double, height: Double, depth: Double, yaw: Double = 0) {
        self.init(center: Vec3(floorCenter.x, floorCenter.y + height / 2, floorCenter.z),
                  size: Vec3(width, height, depth), yaw: yaw)
    }

    /// 선분 a→b가 이 직육면체를 지나는지 판정한다(슬랩 방식).
    func intersects(segmentFrom a: Vec3, to b: Vec3) -> Bool {
        let la = toLocal(a), lb = toLocal(b)
        let d = lb - la
        let half = size / 2
        var tMin = 0.0, tMax = 1.0
        for axis in 0..<3 {
            if abs(d[axis]) < 1e-12 {
                if la[axis] < -half[axis] || la[axis] > half[axis] { return false }
            } else {
                var t1 = (-half[axis] - la[axis]) / d[axis]
                var t2 = (half[axis] - la[axis]) / d[axis]
                if t1 > t2 { swap(&t1, &t2) }
                tMin = max(tMin, t1)
                tMax = min(tMax, t2)
                if tMin > tMax { return false }
            }
        }
        return true
    }

    private func toLocal(_ p: Vec3) -> Vec3 {
        let v = p - center
        let c = cos(-yaw), s = sin(-yaw)
        return Vec3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c)
    }
}

/// 가시 비율을 계산할 대상인 무대.
struct StageTarget: Hashable, Sendable {
    /// 무대가 놓인 바닥면에서의 중심
    var floorCenter: Vec3
    var width: Double
    var depth: Double
    /// 무대 단 높이
    var platformHeight: Double
    var yaw: Double
    /// 무대 단 위에서 출연자가 차지하는 높이. 이 범위의 점들이 보이는지를 센다.
    var performerHeight: Double = 2.0

    /// 무대 단 자체도 뒤쪽 점을 가릴 수 있으므로 가림 물체로 취급한다.
    var platformOccluder: OccluderBox? {
        guard platformHeight > 0.05 else { return nil }
        // 표본 점이 단 윗면에 닿아 스스로 가려지는 일을 막기 위해 윗면을 2cm 낮춘다.
        return OccluderBox(floorCenter: floorCenter, width: width, height: platformHeight - 0.02, depth: depth, yaw: yaw)
    }

    /// 무대 위 출연자 영역을 고르게 덮는 표본 점.
    func samplePoints(columns: Int = 9, rows: Int = 5, levels: Int = 4) -> [Vec3] {
        var points: [Vec3] = []
        points.reserveCapacity(columns * rows * levels)
        let c = cos(yaw), s = sin(yaw)
        for i in 0..<columns {
            let u = columns == 1 ? 0 : (Double(i) / Double(columns - 1) - 0.5) * width * 0.96
            for j in 0..<rows {
                let w = rows == 1 ? 0 : (Double(j) / Double(rows - 1) - 0.5) * depth * 0.96
                for k in 0..<levels {
                    let h = platformHeight + performerHeight * (Double(k) + 0.5) / Double(levels)
                    points.append(Vec3(floorCenter.x + u * c + w * s, floorCenter.y + h, floorCenter.z - u * s + w * c))
                }
            }
        }
        return points
    }
}

/// 앞줄 관객의 배치. 공연장 모델에서 측정한 값이 없으면 화면에서 조정할 수 있는 가정값을 쓴다.
struct FrontRowConfig: Hashable, Sendable {
    /// 관람 위치에서 앞줄 관객까지의 수평 거리(미터)
    var distance: Double = 1.0
    /// 앞줄 바닥이 관람 위치 바닥보다 낮은 정도(미터). 평지면 0.
    var drop: Double = 0.0
    /// 기립한 관객의 키(미터). 요구 사양의 1.7m.
    var standingHeight: Double = 1.7
    /// 가림 벽의 가로 폭(미터)
    var width: Double = 8.0
    var thickness: Double = 0.35
}

struct SightlineResult: Hashable, Sendable {
    var visibleCount: Int
    var totalCount: Int

    var ratio: Double { totalCount == 0 ? 0 : Double(visibleCount) / Double(totalCount) }
    /// 화면과 VoiceOver에 쓰는 5% 단위 반올림 값(예: 약 70%)
    var roundedPercent: Int { Int((ratio * 20).rounded()) * 5 }
}

/// 좌석 시야의 무대 가시 비율 계산. 순수 계산이며 단위 테스트 대상이다.
enum SightlineCalculator {
    /// 휠체어 사용자의 눈높이(미터). 요구 사양의 1.2m.
    static let wheelchairEyeHeight = 1.2
    static let seatedEyeHeight = 1.15
    /// 기획사 모드에서 "기준 미달"로 경고하는 기본 기준(가시 비율). 법정 기준이 아니라 앱이 둔 기본값이며 화면에서 바꿀 수 있다.
    static let defaultWarningThreshold = 0.5

    /// 눈 위치에서 무대 표본 점까지의 선분이 가림 물체에 막히지 않는 비율.
    /// - Parameter meshBlocked: 공연장 3D 모델(난간, 구조물 등)에 막히는지 묻는 추가 판정. 없으면 직육면체만 본다.
    static func visibility(eye: Vec3, target: StageTarget, occluders: [OccluderBox],
                           meshBlocked: ((Vec3, Vec3) -> Bool)? = nil) -> SightlineResult {
        let points = target.samplePoints()
        var boxes = occluders
        if let platform = target.platformOccluder { boxes.append(platform) }
        var visible = 0
        for point in points {
            if boxes.contains(where: { $0.intersects(segmentFrom: eye, to: point) }) { continue }
            if let meshBlocked, meshBlocked(eye, point) { continue }
            visible += 1
        }
        return SightlineResult(visibleCount: visible, totalCount: points.count)
    }

    /// 관람 위치 앞줄에 기립한 관객을 가림 벽 하나로 나타낸다.
    static func standingAudience(viewerFloor: Vec3, stageCenter: Vec3, config: FrontRowConfig = FrontRowConfig()) -> OccluderBox {
        var forward = Vec3(stageCenter.x - viewerFloor.x, 0, stageCenter.z - viewerFloor.z)
        let length = simd_length(forward)
        forward = length < 1e-9 ? Vec3(0, 0, -1) : forward / length
        let base = Vec3(viewerFloor.x + forward.x * config.distance,
                        viewerFloor.y - config.drop,
                        viewerFloor.z + forward.z * config.distance)
        // 벽의 깊이 축(z)이 forward를 향하도록 회전한다.
        let yaw = atan2(forward.x, forward.z)
        return OccluderBox(floorCenter: base, width: config.width, height: config.standingHeight,
                           depth: config.thickness, yaw: yaw)
    }

    static func eye(atFloor floor: Vec3, height: Double = wheelchairEyeHeight) -> Vec3 {
        Vec3(floor.x, floor.y + height, floor.z)
    }
}
