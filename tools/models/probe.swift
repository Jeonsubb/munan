// 변환된 .scn 모델에서 수직 방향으로 광선을 쏘아 바닥 높이를 읽는다.
// usage: probe <model.scn> profile <x0> <z0> <x1> <z1> <steps>   (두 점 사이를 따라 가장 높은 면의 y를 출력, roof 제외)
//        probe <model.scn> point <x> <z> [...]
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
