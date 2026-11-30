import SceneKit
import SwiftUI
import UIKit

/// 기획사 모드에서 3D 공간에 배치하는 물체.
struct PlannerObject: Identifiable, Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case stage, screen, console

        var title: LocalizedStringResource {
            switch self {
            case .stage: return "무대"
            case .screen: return "스크린"
            case .console: return "콘솔 부스"
            }
        }

        var symbolName: String {
            switch self {
            case .stage: return "music.mic"
            case .screen: return "tv"
            case .console: return "slider.horizontal.3"
            }
        }
    }

    var id: String
    var kind: Kind
    /// 바닥 중심의 모델 좌표(미터)
    var x: Double
    var z: Double
    var floorY: Double
    var yawDeg: Double
    var width: Double
    var depth: Double
    var height: Double

    var floorCenter: Vec3 { Vec3(x, floorY, z) }
    var yaw: Double { yawDeg * .pi / 180 }

    var occluder: OccluderBox { OccluderBox(floorCenter: floorCenter, width: width, height: height, depth: depth, yaw: yaw) }

    var stageTarget: StageTarget {
        StageTarget(floorCenter: floorCenter, width: width, depth: depth, platformHeight: height, yaw: yaw)
    }

    static func stage(from preset: SceneConfig.StagePreset) -> PlannerObject {
        PlannerObject(id: "stage", kind: .stage, x: preset.center[safe: 0] ?? 0, z: preset.center[safe: 2] ?? 0,
                      floorY: preset.center[safe: 1] ?? 0, yawDeg: preset.yawDeg, width: preset.widthM,
                      depth: preset.depthM, height: preset.heightM)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

extension SceneConfig.Viewpoint {
    var floorPoint: Vec3 { Vec3(floor[safe: 0] ?? 0, floor[safe: 1] ?? 0, floor[safe: 2] ?? 0) }
}

/// 공연장 3D 장면. 모델 위에 무대, 기립 관객, 배치 물체를 그리고 카메라를 관람 위치에 둔다.
@MainActor
final class VenueSceneController {
    let scene: SCNScene
    let cameraNode = SCNNode()
    private let overlayNode = SCNNode()
    private let venueNode: SCNNode
    private static let roofCategory = 2

    /// 번들의 `<modelFile>.scn`을 연다. 파일이 없으면 nil.
    init?(modelFile: String, hiddenNodes: [String]) {
        guard let url = Bundle.main.url(forResource: modelFile, withExtension: "scn"),
              let loaded = try? SCNScene(url: url, options: nil) else { return nil }
        scene = loaded
        venueNode = loaded.rootNode.childNode(withName: "venue", recursively: true) ?? loaded.rootNode
        // 지붕 등은 그대로 보이게 두되, 시야 가림 판정에서는 제외한다.
        for name in hiddenNodes {
            loaded.rootNode.childNodes(passingTest: { node, _ in node.name == name }).forEach { node in
                node.enumerateHierarchy { child, _ in child.categoryBitMask = Self.roofCategory }
            }
        }
        let camera = SCNCamera()
        camera.fieldOfView = 62
        camera.zNear = 0.2
        camera.zFar = 600
        cameraNode.camera = camera
        cameraNode.name = "viewer-camera"
        loaded.rootNode.addChildNode(cameraNode)
        overlayNode.name = "overlay"
        loaded.rootNode.addChildNode(overlayNode)
        loaded.background.contents = UIColor(white: 0.93, alpha: 1)
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 900
        let lightNode = SCNNode()
        lightNode.light = ambient
        loaded.rootNode.addChildNode(lightNode)
    }

    // MARK: 카메라

    func setViewerCamera(eye: Vec3, lookAt target: Vec3, yawOffsetDeg: Double = 0, animated: Bool) {
        let apply = {
            self.cameraNode.camera?.usesOrthographicProjection = false
            self.cameraNode.position = SCNVector3(eye.x, eye.y, eye.z)
            self.cameraNode.look(at: SCNVector3(target.x, target.y, target.z), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
            if yawOffsetDeg != 0 {
                self.cameraNode.eulerAngles.y += Float(yawOffsetDeg * .pi / 180)
            }
        }
        run(apply, animated: animated)
    }

    /// 위에서 내려다보는 시점(기획사 모드의 배치 확인용).
    func setOverviewCamera(center: Vec3, distance: Double, animated: Bool) {
        let apply = {
            self.cameraNode.camera?.usesOrthographicProjection = false
            self.cameraNode.position = SCNVector3(center.x, center.y + distance, center.z + distance * 0.55)
            self.cameraNode.look(at: SCNVector3(center.x, center.y, center.z), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        }
        run(apply, animated: animated)
    }

    private func run(_ block: @escaping () -> Void, animated: Bool) {
        if animated {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.6
            block()
            SCNTransaction.commit()
        } else {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0
            block()
            SCNTransaction.commit()
        }
    }

    // MARK: 겹쳐 그리는 물체

    func update(stage: PlannerObject?, others: [PlannerObject], standing: OccluderBox?, markers: [(point: Vec3, highlighted: Bool)] = []) {
        overlayNode.childNodes.forEach { $0.removeFromParentNode() }
        if let stage {
            overlayNode.addChildNode(boxNode(for: stage.occluder, color: UIColor(red: 0.10, green: 0.12, blue: 0.20, alpha: 1), name: "stage"))
            // 무대 위 출연자 위치를 가늠할 수 있도록 사람 크기의 기둥 세 개를 세운다.
            let target = stage.stageTarget
            for offset in [-0.3, 0.0, 0.3] {
                let c = cos(target.yaw), s = sin(target.yaw)
                let u = offset * target.width
                let figure = SCNNode(geometry: SCNCapsule(capRadius: 0.25, height: 1.7))
                figure.geometry?.firstMaterial = Self.material(UIColor(red: 0.95, green: 0.35, blue: 0.10, alpha: 1))
                figure.position = SCNVector3(target.floorCenter.x + u * c, target.floorCenter.y + target.platformHeight + 0.85, target.floorCenter.z - u * s)
                overlayNode.addChildNode(figure)
            }
        }
        for object in others {
            let color: UIColor = object.kind == .screen ? UIColor(red: 0.15, green: 0.35, blue: 0.75, alpha: 1) : UIColor(red: 0.35, green: 0.20, blue: 0.55, alpha: 1)
            overlayNode.addChildNode(boxNode(for: object.occluder, color: color, name: object.id))
        }
        if let standing {
            // 계산에 쓰는 가림 벽과 같은 위치에 사람 모양 기둥을 줄지어 세운다.
            let count = max(Int(standing.size.x / 0.55), 1)
            let c = cos(standing.yaw), s = sin(standing.yaw)
            for index in 0..<count {
                let u = (Double(index) + 0.5) / Double(count) * standing.size.x - standing.size.x / 2
                let person = SCNNode(geometry: SCNCapsule(capRadius: 0.22, height: CGFloat(standing.size.y)))
                person.geometry?.firstMaterial = Self.material(UIColor(white: 0.18, alpha: 1))
                person.position = SCNVector3(standing.center.x + u * c, standing.center.y, standing.center.z - u * s)
                overlayNode.addChildNode(person)
            }
        }
        for marker in markers {
            let node = SCNNode(geometry: SCNCylinder(radius: marker.highlighted ? 0.9 : 0.6, height: 0.15))
            node.geometry?.firstMaterial = Self.material(marker.highlighted ? UIColor(red: 0.85, green: 0.1, blue: 0.1, alpha: 1) : UIColor(red: 0.05, green: 0.35, blue: 0.7, alpha: 1))
            node.position = SCNVector3(marker.point.x, marker.point.y + 0.1, marker.point.z)
            overlayNode.addChildNode(node)
        }
    }

    private func boxNode(for box: OccluderBox, color: UIColor, name: String) -> SCNNode {
        let geometry = SCNBox(width: CGFloat(box.size.x), height: CGFloat(box.size.y), length: CGFloat(box.size.z), chamferRadius: 0)
        geometry.firstMaterial = Self.material(color)
        let node = SCNNode(geometry: geometry)
        node.name = name
        node.position = SCNVector3(box.center.x, box.center.y, box.center.z)
        node.eulerAngles.y = Float(box.yaw)
        return node
    }

    private static func material(_ color: UIColor) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = color
        material.isDoubleSided = true
        return material
    }

    // MARK: 구조물 가림 판정

    /// 눈 위치에서 무대 표본 점까지의 선분이 공연장 구조물(지붕 제외)에 막히는지 본다.
    func meshBlocked(from a: Vec3, to b: Vec3) -> Bool {
        // 시작점 주변의 바닥·난간과 끝점이 닿는 면을 건너뛰기 위해 양 끝을 조금 줄인다.
        let direction = b - a
        let length = simd_length(direction)
        guard length > 1.0 else { return false }
        let unit = direction / length
        let start = a + unit * 0.6
        let end = b - unit * 0.3
        let options: [String: Any] = [
            SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.any.rawValue,
            SCNHitTestOption.backFaceCulling.rawValue: false,
            SCNHitTestOption.categoryBitMask.rawValue: 1,
        ]
        let hits = venueNode.hitTestWithSegment(from: SCNVector3(start.x, start.y, start.z), to: SCNVector3(end.x, end.y, end.z), options: options)
        return !hits.isEmpty
    }
}

/// SceneKit 화면. 손가락으로 돌려 보는 대신 화면의 버튼으로 시점을 바꾸므로 스위치 제어와 음성 명령으로 조작할 수 있다.
struct VenueSceneView: UIViewRepresentable {
    var controller: VenueSceneController

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = controller.scene
        view.pointOfView = controller.cameraNode
        view.allowsCameraControl = false
        view.antialiasingMode = .multisampling2X
        view.isAccessibilityElement = false
        view.rendersContinuously = false
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if view.scene !== controller.scene { view.scene = controller.scene }
        view.pointOfView = controller.cameraNode
    }
}
