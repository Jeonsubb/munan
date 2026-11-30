// 앱 아이콘(1024px)을 그린다. usage: make_icon <out.png>
// 열린 문과 그 안쪽으로 이어지는 점선 경로, 경로 끝의 좌석 표시로 "문 안쪽 지도"를 나타낸다.
import AppKit
import CoreGraphics

let size = 1024
let space = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let colors = [CGColor(red: 0.04, green: 0.20, blue: 0.45, alpha: 1), CGColor(red: 0.05, green: 0.45, blue: 0.70, alpha: 1)] as CFArray
let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: size, y: size), options: [])

let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
// 문틀
ctx.setStrokeColor(white)
ctx.setLineWidth(46)
ctx.setLineJoin(.round)
ctx.setLineCap(.round)
let frame = CGMutablePath()
frame.move(to: CGPoint(x: 250, y: 190))
frame.addLine(to: CGPoint(x: 250, y: 834))
frame.addLine(to: CGPoint(x: 600, y: 834))
frame.addLine(to: CGPoint(x: 600, y: 190))
ctx.addPath(frame)
ctx.strokePath()
// 열린 문짝
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
let leaf = CGMutablePath()
leaf.move(to: CGPoint(x: 250, y: 190))
leaf.addLine(to: CGPoint(x: 250, y: 834))
leaf.addLine(to: CGPoint(x: 420, y: 760))
leaf.addLine(to: CGPoint(x: 420, y: 250))
leaf.closeSubpath()
ctx.addPath(leaf)
ctx.fillPath()
// 문 안쪽으로 이어지는 경로
ctx.setLineWidth(34)
ctx.setLineDash(phase: 0, lengths: [8, 70])
let route = CGMutablePath()
route.move(to: CGPoint(x: 150, y: 150))
route.addCurve(to: CGPoint(x: 520, y: 330), control1: CGPoint(x: 300, y: 150), control2: CGPoint(x: 430, y: 220))
route.addCurve(to: CGPoint(x: 790, y: 560), control1: CGPoint(x: 620, y: 440), control2: CGPoint(x: 720, y: 430))
ctx.addPath(route)
ctx.strokePath()
ctx.setLineDash(phase: 0, lengths: [])
// 경로 끝의 좌석 표시
ctx.setFillColor(CGColor(red: 1.0, green: 0.80, blue: 0.20, alpha: 1))
ctx.fillEllipse(in: CGRect(x: 715, y: 560, width: 150, height: 150))
ctx.setFillColor(CGColor(red: 0.04, green: 0.20, blue: 0.45, alpha: 1))
ctx.fillEllipse(in: CGRect(x: 765, y: 610, width: 50, height: 50))

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
