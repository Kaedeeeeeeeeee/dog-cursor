// Offline, deterministic preview. No windows, screen capture, pointer changes
// or input injection. Use the product simulation, Metal shader and ball art.
import AppKit
import RedCollarKit

@main @MainActor struct DesktopPreview {
    static let bounds = CGRect(x: 0, y: 0, width: 720, height: 420)
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let pixels = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    static let scale: CGFloat = 2
    static let size = DesktopSize.large
    static let fps = 30
    static let frames = 360
    static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                     _ radius: CGFloat, _ color: Int) {
        rgb(color).setFill()
        NSBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                     xRadius: radius, yRadius: radius).fill()
    }
    static func text(_ label: String, _ x: CGFloat, _ y: CGFloat, _ points: CGFloat, _ color: Int,
                     _ weight: NSFont.Weight = .regular) {
        (label as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
            .font: NSFont.systemFont(ofSize: points, weight: weight), .foregroundColor: rgb(color)
        ])
    }
    static func ease(_ t: Double, _ a: Double, _ b: Double) -> CGFloat {
        let x = max(0, min(1, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }

    // The same points are used for both the fixture and DesktopChase.
    static func point(_ t: Double) -> CGPoint {
        let keys: [(Double, CGFloat, CGFloat)] = [
            (0, 290, 282), (0.45, 290, 282), (1.55, 443, 238), (2.6, 443, 238),
            (3.2, 330, 261), (3.95, 128, 214), (4.18, 128, 214), (5.44, 240, 214),
            (5.91, 240, 214), (6.54, 327, 234), (7.26, 482, 143), (7.5, 482, 143),
            (8.6, 612, 143), (8.94, 612, 143), (9.65, 537, 268),
            (10.57, 290, 282), (12, 290, 282)
        ]
        for (a, b) in zip(keys, keys.dropFirst()) where t <= b.0 {
            let u = ease(t, a.0, b.0)
            return CGPoint(x: a.1 + (b.1 - a.1) * u, y: a.2 + (b.2 - a.2) * u)
        }
        return .zero
    }

    static func fixture(_ c: CGContext, _ t: Double) {
        rect(0, 0, 720, 420, 0, 0xe6ebe5)
        text("Doudou Cursor", 36, 368, 21, 0x142d27, .bold)
        text("桌面跟随    /    模拟轨迹，保留系统指针", 454, 372, 13, 0x39514b, .medium)
        func window(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ tint: Int) {
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -6), blur: 24, color: CGColor(gray: 0, alpha: 0.18))
            rect(x, y, w, h, 16, tint)
            c.restoreGState()
            for (i, col) in [0xff655b, 0xf3bb42, 0x52c653].enumerated() {
                rect(x + 18 + 16 * CGFloat(i), y + h - 25, 10, 10, 5, col)
            }
        }
        window(36, 101, 346, 240, 0xfffefb)
        text("备忘录", 185, 313, 12, 0x776f62, .medium)
        text("周末去公园", 64, 255, 25, 0x202924, .bold)
        let selection = ease(t, 4.18, 5.44)
        if t < 7.42 { rect(128, 201, selection * 112, 25, 2, 0xb6dfff) }
        text("周六下午带豆豆去河边散步。", 64, 203, 16, 0x303c35)
        text("走过小桥，在橡树下集合。", 64, 172, 16, 0x303c35)
        text("查看集合地点", 64, 124, 14, 0x006c58, .semibold)
        window(406, 69, 278, 248, 0x1c2d2a)
        text("出门清单", 518, 289, 12, 0xd5dfd9, .medium)
        for (i, (label, checked)) in [("带上绿色网球", t >= 1.85), ("装好饮用水", true)].enumerated() {
            let y: CGFloat = 238 - CGFloat(i) * 35
            rect(435, y - 8, 16, 16, 5, checked ? 0xa9e6b5 : 0x9db2a9)
            if checked { text("✓", 437, y - 9, 14, 0x143e2d, .bold) }
            else { rect(436.5, y - 6.5, 13, 13, 3.5, 0x1c2d2a) }
            text(label, 464, y - 11, 16, 0xf5fcf6, .medium)
        }
        let travel = ease(t, 7.5, 8.6)
        rect(436, 141, 218, 4, 2, 0x567069)
        rect(436, 141, 46 + travel * 130, 4, 2, 0xa9e6b5)
        rect(474 + travel * 130, 135, 16, 16, 8, 0xffffff)
        text("步行时间", 436, 98, 13, 0xd5dfd9)
        text("\(15 + Int((travel * 30).rounded())) 分钟", 601, 98, 13, 0xf8fcf7, .medium)
        let description: String
        if t < 2.9 { description = "点击小目标，豆豆扑球" }
        else if t < 6.18 { description = "拖动选字，豆豆让开" }
        else if t < 9.2 { description = "调整滑块，网球紧跟指针" }
        else { description = "跨窗口移动，只有豆豆带惯性" }
        text(description, 39, 28, 15, 0x25453b, .semibold)
    }

    static func main() throws {
        _ = NSApplication.shared
        let artist = try Artist(model: .tennis, desktopOnly: true)
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        let side = size.canvasSide, n = Int(side * scale)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: w * 4, space: space, bitmapInfo: pixels),
              let marker = TennisMarker.image(scale: scale) else { throw CocoaError(.coderInvalidValue) }
        c.scaleBy(x: scale, y: scale)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        var chase = DesktopChase(pointer: point(0), bounds: bounds, size: size, at: 0)
        var opening: CGImage?
        for i in 0..<frames {
            try autoreleasepool {
                let t = Double(i) / Double(fps), p = point(t)
                let down = (1.68..<1.85).contains(t) || (4.12..<5.57).contains(t) || (7.42..<8.72).contains(t)
                chase.observe(p, leftDown: down, at: t)
                chase.advance(to: t)
                fixture(c, t)
                let data = try artist.render(chase.frame(at: t), width: n, height: n, quality: 0)
                guard let provider = CGDataProvider(data: data as CFData),
                      let dog = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32,
                                        bytesPerRow: n * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: pixels),
                                        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
                else { throw CocoaError(.coderInvalidValue) }
                c.saveGState()
                c.setAlpha(chase.opacity)
                c.draw(dog, in: CGRect(x: floor(chase.center.x - side / 2), y: floor(chase.center.y - side / 2),
                                       width: side, height: side))
                c.setAlpha(CGFloat(chase.markerOpacity(at: t)))
                let d = TennisMarker.side
                c.draw(marker, in: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d))
                c.restoreGState()
                let cursor: NSCursor = CGRect(x: 64, y: 168, width: 240, height: 60).contains(p) ? .iBeam :
                    (CGRect(x: 428, y: 129, width: 230, height: 28).contains(p) ? .pointingHand : .arrow)
                let origin = CGPoint(x: p.x - cursor.hotSpot.x, y: p.y + cursor.hotSpot.y - cursor.image.size.height)
                cursor.image.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
                // While the pointer is parked, dissolve the changed controls and pose back to the opening.
                if i == 0 { opening = c.makeImage() }
                if t > 11.6, let opening {
                    c.saveGState()
                    c.setAlpha(ease(t, 11.6, 12))
                    c.draw(opening, in: bounds)
                    c.restoreGState()
                }
                c.flush()
                FileHandle.standardOutput.write(Data(bytesNoCopy: c.data!, count: w * h * 4, deallocator: .none))
            }
        }
    }
}
