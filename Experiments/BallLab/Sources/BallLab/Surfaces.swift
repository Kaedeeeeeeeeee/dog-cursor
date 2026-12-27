import AppKit
import QuartzCore
import RedCollarKit

/// Small nonactivating windows. The ball is above ordinary app menus, but
/// both panels yield to protected system surfaces and to the screensaver.
@MainActor final class FloatingSurface: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(view: NSView, level: Int) {
        super.init(contentRect: view.bounds, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        self.level = .init(rawValue: level)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
        isRestorable = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllApplications, .canJoinAllSpaces, .fullScreenAuxiliary,
                              .stationary, .ignoresCycle]
        view.setAccessibilityElement(false)
        contentView = view
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func move(to point: CGPoint) {
        let origin = CGPoint(x: floor(point.x - frame.width * 0.5), y: floor(point.y - frame.height * 0.5))
        if origin != frame.origin { setFrameOrigin(origin) }
    }

    var presentable: Bool {
        isVisible && isOnActiveSpace && !isMiniaturized && alphaValue > 0.99
            && occlusionState.contains(.visible) && ignoresMouseEvents && !isKeyWindow
    }
}

@MainActor final class BallView: NSView {
    static let side: CGFloat = 26
    private let felt = CALayer()
    private let sight = CALayer()
    private var sightScale: CGFloat = 0
    private(set) var showingToy = false
    private(set) var visualCenter: CGPoint?
    private var artwork = [Int: CGImage]()
    private var lastKey = 0
    private(set) var hotSpot: CGPoint?
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
        wantsLayer = true
        for part in [felt, sight] {
            part.bounds = bounds
            part.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(part)
        }
        sight.isHidden = true
    }
    required init?(coder: NSCoder) { nil }

    /// Saturated felt, a dark contour for light pages and a pale outer rim for
    /// dark pages. The smaller pressed variant opens a sight line to the text.
    static func raster(scale: CGFloat, precision: Bool, toy: DesktopBallPlay.Toy? = nil) -> CGImage? {
        let n = Int((side * scale).rounded())
        guard n > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8,
                                bytesPerRow: n * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: side / 2, y: side / 2)
        func circle(_ radius: CGFloat) -> CGRect {
            CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
        }
        let r: CGFloat = toy?.radius ?? (precision ? 6.75 : 9.6)
        if let toy {
            // A shallow crescent of felt disappears under the upper lip.
            // Keep the normal full-size ball and its seam direction at release.
            c.rotate(by: toy.lipAngle)
            let lip = r * (1.22 - 0.69 * toy.grip)
            c.move(to: CGPoint(x: -r * 2, y: -r * 2))
            c.addLine(to: CGPoint(x: lip + r * 0.6, y: -r * 2))
            c.addQuadCurve(to: CGPoint(x: lip + r * 0.6, y: r * 2),
                           control: CGPoint(x: lip - r * 0.6, y: 0))
            c.addLine(to: CGPoint(x: -r * 2, y: r * 2))
            c.closePath()
            c.clip()
            c.rotate(by: -toy.lipAngle)
        }
        let chalk = CGColor(gray: 1, alpha: 1)
        let edge = CGColor(red: 0.03, green: 0.25, blue: 0.065, alpha: 1)
        let colors = [
            CGColor(red: 0.88, green: 1, blue: 0.26, alpha: 1),
            CGColor(red: 0.48, green: 0.92, blue: 0.03, alpha: 1),
            CGColor(red: 0.16, green: 0.69, blue: 0.04, alpha: 1),
        ]
        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray,
                                        locations: [0, 0.56, 1]) else { return nil }
        c.setFillColor(chalk)
        c.fillEllipse(in: circle(r + 1.25))
        c.saveGState()
        c.addEllipse(in: circle(r))
        c.clip()
        c.drawRadialGradient(gradient, startCenter: CGPoint(x: -r * 0.43, y: r * 0.52), startRadius: 0,
                             endCenter: .zero, endRadius: r * 1.12, options: [.drawsAfterEndLocation])
        c.rotate(by: -0.55 + (toy?.spin ?? 0))
        for sign: CGFloat in [-1, 1] {
            let seam = CGMutablePath()
            seam.move(to: CGPoint(x: sign * r * 0.91, y: -r * 0.92))
            seam.addCurve(to: CGPoint(x: sign * r * 0.91, y: r * 0.92),
                          control1: CGPoint(x: sign * r * 0.26, y: -r * 0.39),
                          control2: CGPoint(x: sign * r * 0.26, y: r * 0.39))
            for (stroke, width) in [(edge.copy(alpha: 0.4) ?? edge, 2.45), (chalk, 1.65)] {
                c.addPath(seam)
                c.setStrokeColor(stroke)
                c.setLineWidth(width * r / 9.6)
                c.strokePath()
            }
        }
        c.restoreGState()
        c.setStrokeColor(edge)
        c.setLineWidth(min(1.05, r * 0.17))
        c.strokeEllipse(in: circle(r))
        if toy != nil { return c.makeImage() }
        if precision {
            c.setBlendMode(.clear)
            c.fillEllipse(in: circle(2.5))
            c.setBlendMode(.normal)
            c.setLineWidth(0.8)
            c.strokeEllipse(in: circle(2.5))
        } else {
            c.setFillColor(edge)
            c.fillEllipse(in: circle(1.65))
            c.setFillColor(chalk)
            c.fillEllipse(in: circle(0.85))
        }
        return c.makeImage()
    }

    /// A non-green, high-contrast target stays at the true click location.
    /// It is fully opaque before the felt leaves, even on an all-white page.
    static func reticle(scale: CGFloat) -> CGImage? {
        let n = Int((side * scale).rounded())
        guard n > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8,
                                bytesPerRow: n * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: side / 2, y: side / 2)
        c.setLineCap(.round)
        for (gray, width) in [(CGFloat(0.06), CGFloat(3.4)), (1, 1.5)] {
            c.setStrokeColor(CGColor(gray: gray, alpha: 1))
            c.setLineWidth(width)
            for _ in 0..<4 {
                c.move(to: CGPoint(x: 3.4, y: 0))
                c.addLine(to: CGPoint(x: 8.5, y: 0))
                c.strokePath()
                c.rotate(by: .pi/2)
            }
            c.setFillColor(CGColor(gray: gray, alpha: 1))
            c.fillEllipse(in: CGRect(x: -width/2, y: -width/2, width: width, height: width))
        }
        return c.makeImage()
    }

    func place(_ point: CGPoint, on panel: FloatingSurface, scale: CGFloat, precision: Bool,
               toy: DesktopBallPlay.Toy? = nil) -> Bool {
        guard point.x.isFinite, point.y.isFinite, (1...4).contains(scale),
              let layer, felt.superlayer === layer, sight.superlayer === layer,
              window === panel else { return false }
        let key = Int((scale * 100).rounded()) * 2 + (precision ? 1 : 0)
        let target = toy?.center ?? point
        let carrying = toy != nil
        let image: CGImage?
        if let toy {
            guard !precision, (0...1).contains(toy.grip), toy.grip > 0,
                  (3...10).contains(toy.radius), toy.spin.isFinite, toy.lipAngle.isFinite,
                  abs(target.x - point.x) <= 49, abs(target.y - point.y) <= 49 else { return false }
            image = Self.raster(scale: scale, precision: false, toy: toy)
        } else {
            if artwork[key] == nil { artwork[key] = Self.raster(scale: scale, precision: precision) }
            image = artwork[key]
        }
        guard let texture = image else { return false }
        let reticle = carrying && sightScale != scale ? Self.reticle(scale: scale) : nil
        guard !carrying || sightScale == scale || reticle != nil else { return false }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if showingToy != carrying {
            // One window and one green layer. Resize and move together so
            // neither the previous marker nor a clipped jaw can flash up.
            let side: CGFloat = carrying ? 128 : Self.side
            let rect = CGRect(x: floor(point.x - side/2), y: floor(point.y - side/2), width: side, height: side)
            panel.setFrame(rect, display: false)
        } else { panel.move(to: point) }
        let origin = panel.frame.origin
        let anchor = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        let focus = CGPoint(x: target.x - origin.x, y: target.y - origin.y)
        if let reticle {
            sight.contentsScale = scale
            sight.contents = reticle
            sightScale = scale
        }
        if key != lastKey || showingToy || carrying {
            felt.contentsScale = scale
            felt.contents = texture
            lastKey = key
        }
        if felt.position != focus { felt.position = focus }
        sight.position = anchor
        sight.isHidden = !carrying
        showingToy = carrying
        visualCenter = CGPoint(x: origin.x + felt.position.x, y: origin.y + felt.position.y)
        let cue = carrying ? sight : felt
        hotSpot = CGPoint(x: origin.x + cue.position.x, y: origin.y + cue.position.y)
        return valid(at: point)
    }

    /// Both the hotspot and the single felt layer must still be present.
    /// The lease is never extended for an invisible or displaced sight.
    func valid(at point: CGPoint) -> Bool {
        guard let hotSpot, let window, let layer, !isHiddenOrHasHiddenAncestor,
              !layer.isHidden, layer.opacity > 0.99, sight.isHidden != showingToy else { return false }
        func visible(_ part: CALayer) -> Bool {
            part.superlayer === layer && part.contents != nil && !part.isHidden && part.opacity > 0.99 &&
                bounds.insetBy(dx: 11.5, dy: 11.5).contains(part.position)
        }
        let cue = showingToy ? sight : felt
        return visible(felt) && visible(cue)
            && abs(hotSpot.x - point.x) < 0.001 && abs(hotSpot.y - point.y) < 0.001
            && abs(window.frame.minX + cue.position.x - point.x) < 0.001
            && abs(window.frame.minY + cue.position.y - point.y) < 0.001
    }
}

@MainActor final class CompanionView: NSView {
    private let metal = CAMetalLayer()
    private let artist: Artist
    private(set) var completed = 0
    private(set) var lastGPUTime: Double = 0
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(artist: Artist, side: CGFloat) {
        self.artist = artist
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        metal.device = artist.device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        metal.isOpaque = false
        layer = metal
        wantsLayer = true
    }
    required init?(coder: NSCoder) { nil }

    func render(_ frame: PortraitFrame, scale: CGFloat) throws {
        let side = (bounds.width * scale).rounded()
        if metal.contentsScale != scale || metal.drawableSize.width != side {
            metal.contentsScale = scale
            metal.drawableSize = CGSize(width: side, height: side)
        }
        guard let drawable = metal.nextDrawable() else { return }
        try artist.present(frame, on: drawable) { [weak self] duration in
            self?.completed += 1
            self?.lastGPUTime = duration
        }
    }
}
