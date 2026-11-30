// 자막 한 줄을 투명 배경 PNG로 그린다. usage: make_caption <width> <text> <out.png>
import AppKit

let args = CommandLine.arguments
let width = CGFloat(Double(args[1])!)
let text = args[2]
let padding: CGFloat = 28
let font = NSFont(name: "AppleSDGothicNeo-SemiBold", size: width * 0.036) ?? NSFont.boldSystemFont(ofSize: width * 0.036)
let style = NSMutableParagraphStyle()
style.alignment = .center
style.lineBreakMode = .byWordWrapping
let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: style]
let textWidth = width - padding * 4
let bounds = (text as NSString).boundingRect(with: CGSize(width: textWidth, height: 2000),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
let height = ceil(bounds.height) + padding * 2
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.clear.set()
NSRect(x: 0, y: 0, width: width, height: height).fill()
NSColor(white: 0, alpha: 0.82).setFill()
NSBezierPath(roundedRect: NSRect(x: padding, y: 0, width: width - padding * 2, height: height), xRadius: 26, yRadius: 26).fill()
(text as NSString).draw(with: NSRect(x: padding * 2, y: padding, width: textWidth, height: ceil(bounds.height)),
                        options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
