// 변환된 .scn 모델에서 수직 방향으로 광선을 쏘아 바닥 높이를 읽는다.
// usage: probe <model.scn> profile <x0> <z0> <x1> <z1> <steps>   (두 점 사이를 따라 가장 높은 면의 y를 출력, roof 제외)
//        probe <model.scn> point <x> <z> [...]
//        probe <model.scn> vis <eyeY> <targetX> <targetY> <targetZ> <halfX> <halfZ> <x> <z> [...]  (눈 위치마다 목표 상자 표본 점이 보이는 비율)
import Foundation
import SceneKit

let args = CommandLine.arguments
guard args.count >= 3, let scene = try? SCNScene(url: URL(fileURLWithPath: args[1]), options: nil) else { fatalError("usage") }
scene.rootNode.enumerateHierarchy { node, _ in if node.name == "roof" { node.isHidden = true } }

func hits(x: Double, z: Double) -> [(Double, String)] {
    let options: [String: Any] = [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.all.rawValue,
                                  SCNHitTestOption.backFaceCulling.rawValue: false,
                                  SCNHitTestOption.ignoreHiddenNodes.rawValue: true]
    let result = scene.rootNode.hitTestWithSegment(from: SCNVector3(x, 60, z), to: SCNVector3(x, -5, z), options: options)
    return result.map { (Double($0.worldCoordinates.y), $0.node.name ?? "?") }.sorted { $0.0 > $1.0 }
}

if args[2] == "profile", args.count >= 8 {
    let x0 = Double(args[3])!, z0 = Double(args[4])!, x1 = Double(args[5])!, z1 = Double(args[6])!, n = Int(args[7])!
    for i in 0...n {
        let t = Double(i) / Double(n)
        let x = x0 + (x1 - x0) * t, z = z0 + (z1 - z0) * t
        let h = hits(x: x, z: z)
        let top = h.prefix(3).map { String(format: "%.2f(%@)", $0.0, $0.1) }.joined(separator: " ")
        print(String(format: "x=%7.2f z=%7.2f r=%6.2f  ", x, z, (x * x + z * z).squareRoot()) + top)
    }
} else if args[2] == "point" {
    var i = 3
    while i + 1 < args.count {
        let x = Double(args[i])!, z = Double(args[i + 1])!
        print(String(format: "x=%.2f z=%.2f ", x, z) + hits(x: x, z: z).prefix(5).map { String(format: "%.2f(%@)", $0.0, $0.1) }.joined(separator: " "))
        i += 2
    }
}

if args[2] == "vis", args.count >= 11 {
    let eyeY = Double(args[3])!, tx = Double(args[4])!, ty = Double(args[5])!, tz = Double(args[6])!, hx = Double(args[7])!, hz = Double(args[8])!
    let venue = scene.rootNode.childNode(withName: "venue", recursively: true) ?? scene.rootNode
    scene.rootNode.enumerateHierarchy { node, _ in
        if node.name == "roof" { node.enumerateHierarchy { child, _ in child.categoryBitMask = 2 } }
    }
    let options: [String: Any] = [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.any.rawValue,
                                  SCNHitTestOption.backFaceCulling.rawValue: false,
                                  SCNHitTestOption.categoryBitMask.rawValue: 1]
    var i = 9
    while i + 1 < args.count {
        let ex = Double(args[i])!, ez = Double(args[i + 1])!
        var visible = 0, total = 0
        for a in stride(from: -1.0, through: 1.0, by: 0.25) {
            for b in stride(from: -1.0, through: 1.0, by: 0.5) {
                for h in [0.5, 1.0, 1.5] {
                    let p = SIMD3<Double>(tx + a * hx, ty + h, tz + b * hz)
                    let e = SIMD3<Double>(ex, eyeY, ez)
                    let d = p - e
                    let len = (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
                    let u = d / len
                    let s0 = e + u * 0.6, s1 = p - u * 0.3
                    let hits = venue.hitTestWithSegment(from: SCNVector3(s0.x, s0.y, s0.z), to: SCNVector3(s1.x, s1.y, s1.z), options: options)
                    total += 1
                    if hits.isEmpty { visible += 1 }
                }
            }
        }
        print(String(format: "eye x=%.1f y=%.2f z=%.1f  visible %d/%d", ex, eyeY, ez, visible, total))
        i += 2
    }
}
