// Compile once against Build 2 (-D BEFORE) and once against the integrated
// package. No window, global input, pointer changes, timers or event posting.
import AppKit
import RedCollarKit

@main @MainActor struct DesktopScenePreview {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    static let scale: CGFloat = 2
    static let width = 1440, height = 864
    static let area = CGRect(x: 24, y: 44, width: 672, height: 336)
    static let wide = CGRect(x: -2450, y: -780, width: 4900, height: 1560)
    static let args = CommandLine.arguments
    static let demo = args[1]
    static let trace = args.contains("--trace")
    static let highRate = args.contains("--60fps")
    static let sprint = demo == "sprint"
    static let seconds = sprint ? 7 : demo == "play" ? 12 : 26
    static let size: DesktopSize = sprint || args.contains("--small") ? .small : .large
    static let bounds = sprint ? wide : area
    static let keys: [(Double, CGFloat, CGFloat)] = [
        (0, 153, 156), (0.80, 153, 156), (0.80, 616, 321), (1.60, 648, 308),
        (1.68, 648, 308), (1.68, 88, 206), (3.73, 88, 206),
        (4.24, 105, 378), (4.90, 105, 378), (4.90, 135, 55), (6.38, 135, 55),
        (7.26, 317, 149), (7.89, 398, 161), (9.65, 398, 161),
        (10.18, 192, 239), (10.32, 192, 239), (11.50, 539, 239),
        (19.90, 539, 239), (19.90, 50, 101), (20.60, 24.25, 46.75), (26, 24.25, 46.75)
    ]
    static func input(_ t: Double) -> (CGPoint, Bool) {
        if sprint {
            return (CGPoint(x: t < 0.45 ? -2200.25 : t < 4.15 ? 2127.375 : -2091.5, y: -110.75),false)
        }
        if demo == "play" { return (CGPoint(x: 198.5, y: 226.25),false) }
        for (a,b) in zip(keys,keys.dropFirst()) where t < b.0 {
            let x = max(0,min(1,(t-a.0)/(b.0-a.0)))
            let u = x*x*(3-2*x)
            let down = (8.54..<8.71).contains(t) || (10.32..<11.60).contains(t)
            return (CGPoint(x: a.1+(b.1-a.1)*u, y: a.2+(b.2-a.2)*u),down)
        }
        return (CGPoint(x: keys.last!.1,y: keys.last!.2), false)
    }
    static func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
    static func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                      _ rgb: Int = 0x324d49, _ weight: NSFont.Weight = .regular) {
        (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: color(rgb)
        ])
    }
    static func box(_ rect: CGRect, _ radius: CGFloat, _ hex: Int, _ alpha: CGFloat = 1) {
        color(hex,alpha).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }
    static func fixture(_ t: Double, _ phase: String, _ p: CGPoint, _ speed: CGFloat, _ center: CGPoint) {
        box(CGRect(x:0,y:0,width:720,height:432),0,0xf6f6f1)
        box(area,16,0xe3eae8)
        #if BALL_LAB && BEFORE
        label("网球 Lab   /   1.0",28,393,19,0x203a36,.bold)
        #elseif BALL_LAB
        label("网球 Lab   /   1.1",28,393,19,0x203a36,.bold)
        #elseif BEFORE
        label("Build 2   /   原版",28,393,19,0x203a36,.bold)
        #else
        label("豆豆   /   集成版",28,393,19,0x203a36,.bold)
        #endif
        let description: String
        if sprint {
            description = "小号  ·  急速折返"
        } else if demo == "play" {
            description = size == .small ? "小号  ·  停球拾放" : "大号  ·  停球拾放"
        } else {
            switch t {
            case ..<1.68: description = "球突然跳远"
            case ..<3.73: description = "空中折返"
            case ..<6.38: description = "上下追逐"
            case ..<8.54: description = "先快后慢"
            case ..<9.65: description = "原地轻点"
            case ..<11.60: description = "拖动选字"
            case ..<19.90: description = "停止移动鼠标"
            case ..<21.40: description = "突然移走鼠标"
            default: description = "停在边缘"
            }
        }
        label(description,291,395,15,0x24594c,.semibold)
        label(String(format:"%05.2f  /  %02d.00 s",t,seconds),579,396,14,0x4f615b,.medium)
        let names = ["original":"旧跟随", "watching":"观察", "noticing":"发现网球", "turning":"转身",
                     "pursuing":"追球", "leaping":"腾空", "recovering":"落地", "yielding":"让开",
                     "resting":"坐下", "approaching":"靠近", "sniffing":"闻球", "pickingUp":"拾球",
                     "playing":"叼着玩", "puttingDown":"放下", "backingAway":"退回", "click":"轻点扑球"]
        label(names[phase] ?? phase,28,13,13,0x265b50,.semibold)
        label(String(format:"%5.0f pt/s",speed),117,13,13,0x52665f,.medium)
        label("同轨迹离屏回放    /    仅模拟输入",505,13,12,0x53675f,.medium)
        if sprint {
            box(CGRect(x:305, y:60, width:375, height:304),12,0xfdfcf9)
            label("原始比例",115,330,13,0x52665f,.medium)
            label("同一帧放大 4 倍",440,330,13,0x52665f,.medium)
            for k in 0..<2 {
                let scale: CGFloat = k == 0 ? 1 : 4
                let x: CGFloat = k == 0 ? 147 : 493
                let y = 202 - 16 * scale
                let offset = center.x.truncatingRemainder(dividingBy: 12) * scale
                box(CGRect(x:x-102,y:y,width:204,height:0.75),0,0xa2b7b0)
                for i in -12...12 {
                    let delta = CGFloat(i)*12*scale-offset
                    if abs(delta)<102 {
                        box(CGRect(x:x+delta,y:y-3,width:1,height:4),0,0x8aa49c)
                    }
                }
            }
            return
        }
        for x in stride(from: 40, through: 684, by: 20) {
            for y in stride(from: 57, through: 375, by: 20) {
                box(CGRect(x:CGFloat(x),y:CGFloat(y),width:1.6,height:1.6),0.8,0x97b2a7,0.45)
            }
        }
        if demo == "play" {
            box(CGRect(x:358,y:58,width:323,height:307),12,0xfdfcf9)
            label("同一帧放大 2 倍",377,336,12,0x52665f,.medium)
        } else if (9.65..<12.34).contains(t) {
            box(CGRect(x:130,y:212,width:472,height:54),10,0xffffff,0.94)
            if t > 10.32 { box(CGRect(x:192,y:227,width:p.x-192,height:24),2,0xb8d8fc) }
            label("周六去河边散步。记得带上豆豆的绿网球和水。",166,226,17,0x243933)
        }
    }

    static func main() throws {
        let n = Int(size.canvasSide * scale)
        guard let c = CGContext(data: nil, width:width, height:height, bitsPerComponent:8,
                                bytesPerRow:width*4, space:space, bitmapInfo:format)
        else { throw CocoaError(.coderInvalidValue) }
        var artist: Artist?
        if trace {
            print("t,px,py,x,y,speed,heading,yaw,pitch,eyeX,eyeY,alpha,phase,down,drag,bodyY,footY,grip,ballX,ballY,hz")
        } else {
            _ = NSApplication.shared
            artist = try Artist(model:.tennis, desktopOnly:true)
            c.scaleBy(x:scale,y:scale)
            NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:false)
        }
        let first = input(0).0
        #if BEFORE
        var dog = DesktopChase(pointer:first,bounds:bounds,size:size,at:0)
        #else
        var scene = DesktopScene(input: DesktopInput(point:first,held:false,leftPressCount:0),
                                 bounds:bounds,size:size,at:0,seed:7)
        #endif
        var previous = first, down = false, presses: UInt32 = 0
        var oldCenter = CGPoint.zero, nextDraw = 0
        var frame = PortraitFrame()
        var lastData: Data?
        var lastTime = -1.0
        var speed: CGFloat = 0
        for i in 0..<(seconds*60) {
            try autoreleasepool {
                let t = Double(i)/60
                let (p, held) = input(t)
                if held && !down { presses &+= 1 }
                let changed = previous != p || held != down
                previous = p
                down = held
                #if BEFORE
                dog.observe(p,leftDown:held,at:t)
                let fps = dog.framesPerSecond(at:t,reducedMotion:false,lowPower:false)
                #else
                scene.observe(DesktopInput(point:p,held:held,leftPressCount:presses),at:t)
                let fps = scene.cadence(at:t)
                #endif
                let draw = fps > 0 && (i >= nextDraw || changed)
                if draw {
                    #if BEFORE
                    dog.advance(to:t)
                    frame = dog.frame(at:t)
                    #else
                    let base = scene.advance(to:t)
                    frame = scene.aligned(base,panelCenter:CGPoint(x:floor(scene.center.x),y:floor(scene.center.y)))
                    #endif
                    nextDraw = i + 60/fps
                    lastData = nil
                }
                #if BEFORE
                let center = dog.center, phase = "original", ball = p, grip: CGFloat = 0
                #else
                let dog = scene.chase
                let center = scene.center, ball = scene.toy?.center ?? p, grip = scene.toy?.grip ?? 0
                let phase = scene.visit?.phase.rawValue ?? (t - dog.lastPounce < 0.67 ? "click" : dog.phase.rawValue)
                #endif
                if draw {
                    if lastTime >= 0 { speed = hypot(center.x-oldCenter.x,center.y-oldCenter.y)/CGFloat(t-lastTime) }
                    oldCenter = center
                    lastTime = t
                } else if fps == 0 { speed = 0 }
                if trace {
                    let a = frame.actor
                    print("\(t),\(p.x),\(p.y),\(center.x),\(center.y),\(speed),\(a.heading),\(a.yaw),\(a.pitch),\(a.glance.x),\(a.glance.y),\(dog.opacity),\(phase),\(held ? 1 : 0),\(dog.dragging ? 1 : 0),\(a.body.y),\(a.paws.map(\.y).min()!),\(grip),\(ball.x),\(ball.y),\(fps)")
                    return
                }
                guard highRate || i.isMultiple(of:2) else { return }
                fixture(t,phase,p,speed,center)
                if lastData == nil { lastData = try artist!.render(frame,width:n,height:n,quality:0) }
                guard let data = lastData, let provider = CGDataProvider(data:data as CFData),
                      let image = CGImage(width:n,height:n,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:n*4,
                                        space:space,bitmapInfo:CGBitmapInfo(rawValue:format),provider:provider,
                                        decode:nil,shouldInterpolate:false,intent:.defaultIntent)
                else { throw CocoaError(.coderInvalidValue) }
                #if BALL_LAB && BEFORE
                let ring = BallView.raster(scale:scale, precision:held)
                #elseif BALL_LAB
                let ring = BallView.raster(scale:scale, precision:held, toy:scene.toy)
                #elseif BEFORE
                let ring = TennisMarker.image(scale:scale)
                #else
                let ring = TennisMarker.image(scale:scale,toy:scene.toy)
                #endif
                @MainActor func render() {
                    c.saveGState()
                    let side = size.canvasSide
                    #if BALL_LAB
                    let d = BallView.side
                    #else
                    let d = TennisMarker.side
                    #endif
                    c.setAlpha(dog.opacity)
                    c.draw(image,in:CGRect(x:floor(center.x)-side/2,y:floor(center.y)-side/2,width:side,height:side))
                    #if BALL_LAB
                    let alpha: CGFloat = 1
                    #else
                    let alpha = CGFloat(dog.markerOpacity(at:t))
                    #endif
                    c.setAlpha(alpha+(1-alpha)*grip)
                    c.draw(ring!,in:CGRect(x:ball.x-d/2,y:ball.y-d/2,width:d,height:d))
                    #if !BEFORE
                    if grip > 0 {
                        #if BALL_LAB
                        c.setAlpha(1)
                        let sight = BallView.reticle(scale:scale)
                        #else
                        c.setAlpha(grip)
                        let sight = TennisMarker.image(scale:scale,sightOnly:true)
                        #endif
                        c.draw(sight!,in:CGRect(x:p.x-d/2,y:p.y-d/2,width:d,height:d))
                    }
                    #endif
                    c.restoreGState()
                }
                if sprint {
                    for k in 0..<2 {
                        c.saveGState()
                        let zoom: CGFloat = k == 0 ? 1 : 4
                        let x: CGFloat = k == 0 ? 147 : 493
                        c.clip(to:CGRect(x:x-(k == 0 ? 112 : 168),y:75,width:k == 0 ? 224:336,height:249))
                        c.translateBy(x:x,y:202)
                        c.scaleBy(x:zoom,y:zoom)
                        c.translateBy(x:-center.x,y:-center.y)
                        c.interpolationQuality = .none
                        render()
                        c.restoreGState()
                    }
                } else {
                    render()
                    if demo == "play" {
                        c.saveGState()
                        let inset = CGRect(x:360,y:63,width:319,height:265)
                        let k = size.pointsPerUnit
                        func focus(_ target: CGFloat, _ actual: CGFloat, _ margin: CGFloat) -> CGFloat {
                            min(actual + margin, max(actual - margin, target + 0.4 * (actual - target)))
                        }
                        let x = focus(p.x, center.x, inset.width/4 - 3.14*k)
                        let y = focus(p.y, center.y, inset.height/4 - 2.2*k)
                        c.clip(to:inset)
                        c.translateBy(x:inset.midX,y:inset.midY)
                        c.scaleBy(x:2,y:2)
                        c.translateBy(x:-x,y:-y)
                        render()
                        c.restoreGState()
                    }
                }
                c.flush()
                FileHandle.standardOutput.write(Data(bytesNoCopy:c.data!,count:width*height*4,deallocator:.none))
            }
        }
    }
}
