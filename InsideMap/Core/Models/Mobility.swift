import Foundation

/// 이동 유형. 선택에 따라 경로 선택 기준과 안내 문구가 달라진다.
enum MobilityType: String, CaseIterable, Codable, Sendable, Identifiable {
    case manualWheelchair, powerWheelchair, stroller, walkingAid

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .manualWheelchair: return "수동 휠체어"
        case .powerWheelchair: return "전동 휠체어"
        case .stroller: return "유아차"
        case .walkingAid: return "보행 보조"
        }
    }

    var symbolName: String {
        switch self {
        case .manualWheelchair: return "figure.roll"
        case .powerWheelchair: return "figure.roll.runningpace"
        case .stroller: return "stroller"
        case .walkingAid: return "figure.walk.motion"
        }
    }

    /// 소요 시간 추정에 쓰는 이동 속도(m/s). 공연장에서 측정한 값이 아니라 앱이 둔 가정값이며 화면에 "추정"으로 표기한다.
    var assumedSpeedMetersPerSecond: Double {
        switch self {
        case .manualWheelchair: return 0.8
        case .powerWheelchair: return 1.1
        case .stroller: return 1.0
        case .walkingAid: return 0.6
        }
    }

    /// 계단 구간을 경로에서 완전히 제외하는지 여부.
    var excludesStairs: Bool {
        switch self {
        case .manualWheelchair, .powerWheelchair, .stroller: return true
        case .walkingAid: return false
        }
    }

    /// 이동 유형별로 덧붙이는 안내 문구.
    var guidance: LocalizedStringResource {
        switch self {
        case .manualWheelchair:
            return "경사 정보가 확인되지 않은 구간은 동행인의 도움을 받을 수 있도록 준비하세요."
        case .powerWheelchair:
            return "엘리베이터 탑승 전 문 폭과 내부 크기를 현장에서 확인하세요. 문 폭 정보는 공개 데이터에 없습니다."
        case .stroller:
            return "객석 안으로 유아차를 가지고 들어갈 수 있는지와 보관 장소는 공연마다 다를 수 있으니 주최 측 안내를 확인하세요."
        case .walkingAid:
            return "계단이 포함된 경로는 마지막 대안으로만 안내합니다. 난간 유무는 현장에서 확인하세요."
        }
    }
}

/// 3D 좌석 시야와 기획사 모드에서 쓰는 공연장별 장면 설정(scene_<공연장>.json).
struct SceneConfig: Codable, Hashable, Sendable {
    struct StagePreset: Codable, Hashable, Sendable {
        /// 무대 바닥 중심의 모델 좌표 [x, y, z] (미터, y가 위)
        var center: [Double]
        var widthM: Double
        var depthM: Double
        /// 무대 단 높이
        var heightM: Double
        var yawDeg: Double
        var verified: Bool
        var note: LocalizedText?
    }

    struct Viewpoint: Codable, Hashable, Sendable, Identifiable {
        var id: String
        var zoneId: String?
        var name: LocalizedText
        /// 관람 위치 바닥의 모델 좌표 [x, y, z]
        var floor: [Double]
        var isWheelchair: Bool
        /// 앞줄까지의 수평 거리와 앞줄 바닥이 낮은 정도. 모델에서 측정하지 못했으면 nil이며 화면에서 가정값을 쓴다.
        var frontRowDistanceM: Double?
        var frontRowDropM: Double?
        var verified: Bool
        var note: LocalizedText?
    }

    /// 위에서 내려다본 모델 렌더링 이미지(기획사 모드의 배치도 배경). 이미지 중심이 모델 원점이다.
    struct TopView: Codable, Hashable, Sendable {
        var image: String
        var pixelsPerMeter: Double
        var widthPx: Double
        var heightPx: Double
    }

    var venueId: String
    var modelFile: String?
    var modelNote: LocalizedText?
    /// 내부 시점을 가리지 않도록 숨기는 노드 이름(예: roof)
    var hiddenNodes: [String]
    var stage: StagePreset?
    var viewpoints: [Viewpoint]
    /// 층별 평면도 가로 전체가 실제로 몇 미터인지. 3D 모델 실측으로 구한 경우에만 채운다.
    var planWidthMeters: [String: Double]?
    var planWidthNote: LocalizedText?
    var topView: TopView?
}
