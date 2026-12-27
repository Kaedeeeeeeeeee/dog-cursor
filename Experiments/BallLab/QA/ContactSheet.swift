// A presentation page around the four original cursor-inclusive PNGs.
// No redrawing, replacement, cropping, or interpolation of the measured area.
import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count == 3 else { exit(2) }
let folder = URL(fileURLWithPath: args[1])
let output = URL(fileURLWithPath: args[2])
let report = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("proof.json"))) as! [String: Any]
let changes = report["cursorChangedPixels"] as! [String: Int]
let point = report["hotspot"] as! [Double]
let rect = report["rect"] as! [Int]
let mode = report["mode"] as! String
let emergency = mode == "crash"
let header = emergency ? "强制退出后，系统指针恢复" : "从系统指针到豆豆的网球"
let labels = ["起初", "先显示网球", "仅显示网球", emergency ? "强制退出后" : (mode == "pause" ? "暂停后" : "到期后")]
let names = ["before", "staged", "during", "after"]
let detail = "\(changes["before"]!)  →  \(changes["during"]!)  →  \(changes["after"]!)"
guard changes["during"] == 0, changes["before"]! > 20, report["samePixelsRaw"] as? Bool == true else { exit(3) }
let edge = point[0] < 11 || point[1] < 11 || point[0] > Double(rect[0] - 11) || point[1] > Double(rect[1] - 11)
let canvas = NSSize(width: 1488, height: 498)
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas.width) * 2,
                              pixelsHigh: Int(canvas.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                              hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
bitmap.size = canvas
guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { exit(4) }
NSGraphicsContext.current = context

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let dark = rgb(0x11291f)
let quiet = rgb(0x4e6258)
let pine = rgb(0x136249)
func line(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat,
          weight: NSFont.Weight = .regular, color: NSColor = dark, mono: Bool = false) {
    let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    (string as NSString).draw(at: .init(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
}
rgb(0xf1f5f1).setFill()
NSBezierPath(rect: NSRect(origin: .zero, size: canvas)).fill()
line("DOUDOU BALL LAB    /    macOS 27.2", x: 44, y: 449, size: 15, weight: .semibold, color: pine, mono: true)
line(header, x: 42, y: 387, size: 37, weight: .semibold)
line("同一落点   ·   真实系统指针   ·   两个独立应用", x: 1027, y: 397, size: 19, color: quiet)
for index in 0..<4 {
    let left: CGFloat = 42 + CGFloat(index * 356)
    let frame = NSRect(x: left, y: 110, width: 336, height: 257)
    let path = NSBezierPath(roundedRect: frame, xRadius: 14, yRadius: 14)
    NSColor.white.setFill()
    path.fill()
    line("0\(index + 1)", x: left + 16, y: 324, size: 16, weight: .medium, color: pine, mono: true)
    line(labels[index], x: left + 50, y: 321, size: 20, weight: .semibold)
    let url = folder.appendingPathComponent(names[index] + ".png")
    let data = try Data(contentsOf: url)
    let source = NSBitmapImageRep(data: data)!
    guard source.pixelsWide == rect[0], source.pixelsHigh == rect[1], let cg = source.cgImage else { exit(5) }
    let area = CGRect(x: left + 3, y: 115 + (204 - CGFloat(rect[1])) / 2,
                      width: CGFloat(rect[0]), height: CGFloat(rect[1]))
    context.cgContext.interpolationQuality = .none
    context.cgContext.draw(cg, in: area)
}
line("系统指针差异像素", x: 42, y: 53, size: 18, weight: .medium, color: quiet)
line(detail, x: 214, y: 48, size: 25, weight: .semibold, color: pine, mono: true)
let tail = edge ? "鼠标停在屏幕边缘，球体随屏幕边界裁切。恢复前后画面完全一致。" : "含指针与不含指针的两路系统录屏对照，恢复前后画面完全一致。"
line(tail, x: 834, y: 54, size: 17, color: quiet)
NSGraphicsContext.current = nil
try bitmap.representation(using: .png, properties: [:])!.write(to: output)
