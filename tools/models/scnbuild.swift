// 경량화된 메시(meta.json + mesh.bin)를 SceneKit .scn 으로 저장하고 확인용 이미지를 렌더링한다.
// 사용법: scnbuild <work_dir> <out.scn> <docs_dir> <venue_id>
import Foundation
import SceneKit
import AppKit
import Metal

struct MeshInfo: Decodable { let name: String; let vertexCount: Int; let triangleCount: Int; let offsets: [[Int]] }
struct BBox: Decodable { let min: [Double]; let max: [Double] }
struct RenderCfg: Decodable { let interiorEye: [Double]?; let interiorTarget: [Double]?; let perspEye: [Double]?; let perspTarget: [Double]?; let topCutY: Double?; let hideInTop: [String]? }
struct Meta: Decodable { let id: String; let meshes: [MeshInfo]; let bbox: BBox; let bboxWithoutRoof: BBox; let render: RenderCfg? }

let args = CommandLine.arguments
guard args.count >= 5 else { print("usage: scnbuild <work_dir> <out.scn> <docs_dir> <venue_id>"); exit(2) }
let work = URL(fileURLWithPath: args[1]), outURL = URL(fileURLWithPath: args[2]), docs = URL(fileURLWithPath: args[3]), vid = args[4]
let meta = try JSONDecoder().decode(Meta.self, from: Data(contentsOf: work.appendingPathComponent("meta.json")))
let bin = try Data(contentsOf: work.appendingPathComponent("mesh.bin"))

let scene = SCNScene()
let model = SCNNode(); model.name = "venue"
scene.rootNode.addChildNode(model)
for m in meta.meshes {
    func slice(_ i: Int) -> Data { bin.subdata(in: m.offsets[i][0] ..< (m.offsets[i][0] + m.offsets[i][1])) }
    let f = MemoryLayout<Float>.size
    let v = SCNGeometrySource(data: slice(0), semantic: .vertex, vectorCount: m.vertexCount, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: f, dataOffset: 0, dataStride: 3 * f)
    let n = SCNGeometrySource(data: slice(1), semantic: .normal, vectorCount: m.vertexCount, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: f, dataOffset: 0, dataStride: 3 * f)
    let c = SCNGeometrySource(data: slice(2), semantic: .color, vectorCount: m.vertexCount, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: f, dataOffset: 0, dataStride: 3 * f)
    let e = SCNGeometryElement(data: slice(3), primitiveType: .triangles, primitiveCount: m.triangleCount, bytesPerIndex: 4)
    let g = SCNGeometry(sources: [v, n, c], elements: [e])
    let mat = SCNMaterial()
    mat.name = m.name
    mat.lightingModel = .constant
    mat.diffuse.contents = NSColor.white
    mat.isDoubleSided = true
    g.materials = [mat]
    let node = SCNNode(geometry: g); node.name = m.name
    model.addChildNode(node)
}
try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let ok = scene.write(to: outURL, options: nil, delegate: nil, progressHandler: nil)
let size = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? Int) ?? 0
print("scn write:", ok, "bytes:", size ?? 0)

// ---------- 렌더링 ----------
let device = MTLCreateSystemDefaultDevice()!
let renderer = SCNRenderer(device: device, options: nil)
renderer.scene = scene
scene.background.contents = NSColor(white: 0.97, alpha: 1)
renderer.autoenablesDefaultLighting = false

func savePNG(_ image: CGImage, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: docs.appendingPathComponent(name))
}
func snapshot(_ cam: SCNNode, _ w: Int, _ h: Int) -> CGImage {
    renderer.pointOfView = cam
    let img = renderer.snapshot(atTime: 0, with: CGSize(width: w, height: h), antialiasingMode: .multisampling4X)
    var rect = CGRect(x: 0, y: 0, width: w, height: h)
    return img.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
}
func setHidden(_ names: [String], _ hidden: Bool) { for n in model.childNodes where names.contains(n.name ?? "") { n.isHidden = hidden } }

let bmin = meta.bboxWithoutRoof.min, bmax = meta.bboxWithoutRoof.max
let sx = bmax[0] - bmin[0], sz = bmax[2] - bmin[2]
let half = max(max(abs(bmin[0]), abs(bmax[0])), 1.0), halfZ = max(max(abs(bmin[2]), abs(bmax[2])), 1.0)
let margin = 6.0
let spanX = 2 * (half + margin), spanZ = 2 * (halfZ + margin)
let ppm = Int(ceil(1600.0 / max(spanX, spanZ)))
let W = Int(ceil(spanX * Double(ppm))), H = Int(ceil(spanZ * Double(ppm)))

// 1) 평면(정사영) 뷰: 이미지 오른쪽 = +X, 이미지 아래쪽 = +Z, 이미지 중심 = 월드 (0, 0)
let hideTop = ["roof"] + (meta.render?.hideInTop ?? [])
setHidden(hideTop, true)
let top = SCNNode(); top.camera = SCNCamera()
top.camera!.usesOrthographicProjection = true
top.camera!.orthographicScale = Double(H) / Double(ppm) / 2.0
let camY = meta.render?.topCutY ?? (meta.bbox.max[1] + 20)
top.camera!.zNear = 0.01; top.camera!.zFar = camY + 100
top.position = SCNVector3(0, camY, 0)
top.eulerAngles = SCNVector3(-Double.pi / 2, 0, 0)
scene.rootNode.addChildNode(top)
// 좌표 검증: 월드 (10, 0, 10) 이 기대한 픽셀에 투영되는지 확인
renderer.pointOfView = top
_ = renderer.snapshot(atTime: 0, with: CGSize(width: W, height: H), antialiasingMode: .none)
let pr = renderer.projectPoint(SCNVector3(10, 0, 10))
let expX = Double(W) / 2 + 10 * Double(ppm), expY = Double(H) / 2 + 10 * Double(ppm)
// projectPoint 의 y 는 이 환경에서 아래쪽이 원점이므로, 위쪽 기준 좌표로 바꿔서 비교한다.
print(String(format: "top view check: project(10,0,10) = (u %.2f, v-from-top %.2f) expected (%.2f, %.2f) [image %dx%d, ppm %d]", Double(pr.x), Double(H) - Double(pr.y), expX, expY, W, H, ppm))
if let mk = ProcessInfo.processInfo.environment["MARKER"] {
    let p = mk.split(separator: ",").compactMap { Double($0) }
    let s = SCNNode(geometry: SCNSphere(radius: 2)); s.geometry!.firstMaterial!.lightingModel = .constant; s.geometry!.firstMaterial!.diffuse.contents = NSColor.red
    s.position = SCNVector3(p[0], camY - 5, p[1]); scene.rootNode.addChildNode(s)
}
let topImg = snapshot(top, W, H)
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(topImg, in: CGRect(x: 0, y: 0, width: W, height: H))
// CGContext 원점은 왼쪽 아래. 이미지 좌표 (u, v: 위에서 아래) -> (u, H - v)
func px(_ x: Double) -> Double { Double(W) / 2 + x * Double(ppm) }
func pyTop(_ z: Double) -> Double { Double(H) / 2 + z * Double(ppm) }   // 이미지 위쪽 기준 v
let gx0 = Int(floor(-spanX / 2 / 10)) * 10, gx1 = Int(ceil(spanX / 2 / 10)) * 10
let gz0 = Int(floor(-spanZ / 2 / 10)) * 10, gz1 = Int(ceil(spanZ / 2 / 10)) * 10
let nsctx = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.current = nsctx
let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .semibold)
func label(_ s: String, _ x: Double, _ yFromTop: Double) {
    let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(red: 0.05, green: 0.15, blue: 0.6, alpha: 1), .backgroundColor: NSColor(white: 1, alpha: 0.85)])
    let sz = a.size()
    a.draw(at: NSPoint(x: x - sz.width / 2, y: Double(H) - yFromTop - sz.height / 2))
}
for gx in stride(from: gx0, through: gx1, by: 10) {
    let u = px(Double(gx)); if u < 0 || u > Double(W) { continue }
    ctx.setStrokeColor(gx == 0 ? CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 0.9) : CGColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 0.45))
    ctx.setLineWidth(gx == 0 ? 2 : 1)
    ctx.move(to: CGPoint(x: u, y: 0)); ctx.addLine(to: CGPoint(x: u, y: Double(H))); ctx.strokePath()
}
for gz in stride(from: gz0, through: gz1, by: 10) {
    let v = pyTop(Double(gz)); if v < 0 || v > Double(H) { continue }
    ctx.setStrokeColor(gz == 0 ? CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 0.9) : CGColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 0.45))
    ctx.setLineWidth(gz == 0 ? 2 : 1)
    ctx.move(to: CGPoint(x: 0, y: Double(H) - v)); ctx.addLine(to: CGPoint(x: Double(W), y: Double(H) - v)); ctx.strokePath()
}
for gx in stride(from: gx0, through: gx1, by: 10) { let u = px(Double(gx)); if u > 40 && u < Double(W) - 40 { label("X\(gx)", u, 14); label("X\(gx)", u, Double(H) - 14) } }
for gz in stride(from: gz0, through: gz1, by: 10) { let v = pyTop(Double(gz)); if v > 34 && v < Double(H) - 34 { label("Z\(gz)", 30, v); label("Z\(gz)", Double(W) - 30, v) } }
label("\(vid)  top view (roof hidden)  \(ppm) px/m  right=+X  down=+Z  grid 10 m", Double(W) / 2, 40)
NSGraphicsContext.current = nil
savePNG(ctx.makeImage()!, "\(vid)_top.png")
print("top: \(W)x\(H) ppm \(ppm) center world (0,0)")

// 2) 조감 뷰 (지붕 숨김)
func lookAt(_ eye: [Double], _ target: [Double], fov: Double) -> SCNNode {
    let n = SCNNode(); n.camera = SCNCamera(); n.camera!.fieldOfView = fov; n.camera!.zNear = 0.2; n.camera!.zFar = 2000
    n.position = SCNVector3(eye[0], eye[1], eye[2])
    scene.rootNode.addChildNode(n)
    n.look(at: SCNVector3(target[0], target[1], target[2]), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
    return n
}
let r = max(half, halfZ)
let pEye = meta.render?.perspEye ?? [r * 1.25, r * 1.15, r * 1.45]
let pTar = meta.render?.perspTarget ?? [0, 0, 0]
savePNG(snapshot(lookAt(pEye, pTar, fov: 50), 1920, 1280), "\(vid)_persp.png")
// 3) 내부 시점 (지붕 표시)
setHidden(hideTop, false)
let iEye = meta.render?.interiorEye ?? [r * 0.55, 8, r * 0.55]
let iTar = meta.render?.interiorTarget ?? [0, 1, 0]
savePNG(snapshot(lookAt(iEye, iTar, fov: 65), 1920, 1280), "\(vid)_interior.png")
let info: [String: Any] = ["scnBytes": size ?? 0, "topImage": ["file": "\(vid)_top.png", "width": W, "height": H, "pixelsPerMeter": ppm,
    "centerWorldXZ": [0, 0], "centerPixel": [Double(W) / 2, Double(H) / 2], "right": "+X", "down": "+Z",
    "formula": "X = (u - width/2) / pixelsPerMeter, Z = (v - height/2) / pixelsPerMeter (u: 왼쪽에서, v: 위에서 센 픽셀)",
    "hiddenNodes": hideTop, "gridSpacingMeters": 10],
    "perspImage": ["file": "\(vid)_persp.png", "eye": pEye, "target": pTar, "hiddenNodes": hideTop],
    "interiorImage": ["file": "\(vid)_interior.png", "eye": iEye, "target": iTar, "fovDeg": 65]]
try! JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted]).write(to: work.appendingPathComponent("render.json"))
print("renders done")
