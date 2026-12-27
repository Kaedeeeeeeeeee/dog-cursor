import AppKit
import QuartzCore
import RedCollarKit

/// Never participates in activation, keyboard focus, clicking, or window cycling.
/// Keep the panels above ordinary content and below menus and system UI.
final class DesktopPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(view: NSView) {
        super.init(contentRect: view.bounds, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        isFloatingPanel = true
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = false
        isExcludedFromWindowsMenu = true
        isRestorable = false
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary,
                              .stationary, .ignoresCycle]
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        view.setAccessibilityElement(false)
        contentView = view
    }

    // AppKit normally moves a window onscreen. The reticle must instead be
    // allowed to straddle a corner or the border between unlike displays.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func move(center: CGPoint) {
        let origin = CGPoint(x: floor(center.x - frame.width / 2),
                             y: floor(center.y - frame.height / 2))
        if frame.origin != origin { setFrameOrigin(origin) }
    }
}

/// A tennis-ball rim with two white seams. The center is genuinely clear.
/// The OS draws its own arrow tip, insertion beam, link hand or resize glyph
/// at the center, above this layer. There is no cursor image or event tap.
final class TennisMarker: NSView {
    static let side: CGFloat = 26
    private let ball = CALayer()
    private let sight = CALayer()
    private(set) var showingToy = false
    private(set) var visualCenter = CGPoint.zero
    private var scale: CGFloat = 0
    private(set) var hotSpot = CGPoint.zero

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        ball.bounds = bounds
        layer?.addSublayer(ball)
        sight.bounds = bounds
        layer?.addSublayer(sight)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func image(scale: CGFloat, toy: DesktopBallPlay.Toy? = nil, sightOnly: Bool = false) -> CGImage? {
        let n = Int((side * scale).rounded())
        guard let canvas = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8,
                                     bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        canvas.scaleBy(x: scale, y: scale)
        canvas.translateBy(x: side / 2, y: side / 2)
        func disk(_ r: CGFloat) -> CGRect { CGRect(x: -r, y: -r, width: r * 2, height: r * 2) }
        let light = CGColor(gray: 1, alpha: 0.98)
        let dark = sightOnly ? CGColor(gray: 0.08, alpha: 0.95) : CGColor(red: 0.075, green: 0.24, blue: 0.03, alpha: 0.92)
        let colors = [CGColor(red: 0.89, green: 1, blue: 0.18, alpha: 1),
                      CGColor(red: 0.52, green: 0.89, blue: 0.06, alpha: 1),
                      CGColor(red: 0.18, green: 0.56, blue: 0.035, alpha: 1)]
        guard let gradient = CGGradient(colorsSpace: canvas.colorSpace, colors: colors as CFArray,
                                        locations: [0, 0.48, 1]) else { return nil }
        let grip = toy?.grip ?? 0
        if !sightOnly {
            let radius = toy?.radius ?? 10
            canvas.scaleBy(x: radius / 10, y: radius / 10)
            if let toy {
                // The upper rear crescent disappears behind the muzzle. The
                // clip turns with the projected jaw, including mirrored poses.
                canvas.rotate(by: toy.lipAngle)
                let lip = 12 - 6.8 * grip
                canvas.move(to: CGPoint(x: -14, y: -14))
                canvas.addLine(to: CGPoint(x: lip + 4, y: -14))
                canvas.addQuadCurve(to: CGPoint(x: lip + 4, y: 14),
                                    control: CGPoint(x: lip - 4, y: 0))
                canvas.addLine(to: CGPoint(x: -14, y: 14))
                canvas.closePath()
                canvas.clip()
                canvas.rotate(by: -toy.lipAngle)
            }
            canvas.saveGState()
            canvas.addEllipse(in: disk(10))
            if grip < 1 { canvas.addEllipse(in: disk(6 * (1 - grip))) }
            canvas.clip(using: .evenOdd)
            canvas.drawLinearGradient(gradient, start: CGPoint(x: -5, y: 9), end: CGPoint(x: 6, y: -9),
                                      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            canvas.rotate(by: -0.55 + (toy?.spin ?? 0))
            canvas.setStrokeColor(light)
            canvas.setLineWidth(1.45 + 0.82 * grip)
            for sign: CGFloat in [-1, 1] {
                canvas.move(to: CGPoint(x: 10 * sign, y: -6))
                canvas.addCurve(to: CGPoint(x: 10 * sign, y: 6),
                                control1: CGPoint(x: 2 * sign, y: -4),
                                control2: CGPoint(x: 2 * sign, y: 4))
                canvas.strokePath()
            }
            canvas.restoreGState()
            for (radius, color, width) in [(10.55, light, 1.0), (10.0, dark, 0.8), (6.0 * (1 - grip), dark, 0.8)] {
                if radius < 0.5 { continue }
                canvas.setStrokeColor(color)
                canvas.setLineWidth(width)
                canvas.strokeEllipse(in: disk(radius))
            }
            if toy != nil { return canvas.makeImage() }
        }
        // Keep the exact click location open on both versions of the sight.
        for _ in 0..<4 {
            canvas.rotate(by: .pi / 2)
            canvas.setLineCap(.round)
            for (color, width) in [(dark, 1.7), (light, 0.78)] {
                canvas.setLineWidth(width)
                canvas.setStrokeColor(color)
                canvas.move(to: CGPoint(x: sightOnly ? 2.7 : 5.1, y: 0))
                canvas.addLine(to: CGPoint(x: 6.8, y: 0))
                canvas.strokePath()
            }
        }
        return canvas.makeImage()
    }

    func place(at point: CGPoint, in panel: DesktopPanel, backingScale: CGFloat, opacity: Float,
               toy: DesktopBallPlay.Toy? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let carrying = toy != nil
        if showingToy != carrying {
            // Enlarge only for the lift. Both layers stay in the same window.
            let side = carrying ? 128 : Self.side
            panel.setContentSize(CGSize(width: side, height: side))
        }
        panel.move(center: point)
        // NSWindow rounds the origin. Put the fractional part back on the
        // marker layer, with implicit position animation explicitly disabled.
        let offset = CGPoint(x: point.x - panel.frame.minX, y: point.y - panel.frame.minY)
        if scale != backingScale || carrying || showingToy {
            if scale != backingScale {
                scale = backingScale
                ball.contentsScale = scale
                sight.contentsScale = scale
                sight.contents = Self.image(scale: scale, sightOnly: true)
            }
            ball.contents = Self.image(scale: scale, toy: toy)
        }
        showingToy = carrying
        sight.position = offset
        sight.opacity = Float(toy?.grip ?? 0)
        let target = toy?.center ?? point
        ball.position = CGPoint(x: target.x - panel.frame.minX, y: target.y - panel.frame.minY)
        ball.opacity = opacity + (1 - opacity) * sight.opacity
        CATransaction.commit()
        hotSpot = CGPoint(x: panel.frame.minX + sight.position.x, y: panel.frame.minY + sight.position.y)
        visualCenter = CGPoint(x: panel.frame.minX + ball.position.x, y: panel.frame.minY + ball.position.y)
    }
}

final class DesktopDogView: NSView {
    private let metal = CAMetalLayer()
    private let artist: Artist
    var onFrame: ((Double) -> Void)?

    init(artist: Artist, side: CGFloat) {
        self.artist = artist
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        metal.device = artist.device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        metal.isOpaque = false
        metal.backgroundColor = NSColor.clear.cgColor
        layer = metal
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func render(_ frame: PortraitFrame, backingScale: CGFloat) throws {
        let side = round(bounds.width * backingScale)
        if metal.drawableSize.width != side || metal.contentsScale != backingScale {
            metal.contentsScale = backingScale
            metal.drawableSize = CGSize(width: side, height: side)
        }
        guard let drawable = metal.nextDrawable() else { return }
        try artist.present(frame, on: drawable, complete: onFrame)
    }
}
