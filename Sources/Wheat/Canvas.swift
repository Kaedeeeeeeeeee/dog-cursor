import AppKit
import MetalKit
import WheatKit

final class Canvas: MTKView {
    let studio = Studio()
    private let painter: Painter
    private var area: NSTrackingArea?
    private var lastTime: CFTimeInterval = 0
    private var currentAction: Action?
    private var previewOnLaunch = true
    private var travel: CGFloat = 0
    private var initialPoint:NSPoint?
    var onUpdate: (() -> Void)?
    var onGPUFrame: ((Double) -> Void)?

    init(painter: Painter) {
        self.painter=painter
        super.init(frame:.zero,device:painter.device)
        colorPixelFormat = .bgra8Unorm
        (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name:CGColorSpace.sRGB)
        enableSetNeedsDisplay=false
        preferredFramesPerSecond=60
        autoResizeDrawable=false
        isPaused=false
        framebufferOnly=true
        setAccessibilityLabel("小麦的活动区域")
    }
    required init(coder: NSCoder) { fatalError("Use init(painter:)") }
    override var acceptsFirstResponder: Bool { true }
    override func updateTrackingAreas() {
        if let area { removeTrackingArea(area) }
        let new=NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect,.enabledDuringMouseDrag],
                               owner:self,userInfo:nil)
        addTrackingArea(new)
        area=new
        super.updateTrackingAreas()
    }

    func startFollowing() { previewOnLaunch=false;studio.follow();redraw() }
    func startDemo() { previewOnLaunch=false;studio.replay();redraw() }
    func setCompact(_ enabled: Bool) { studio.compact=enabled;redraw() }
    func togglePause() { studio.paused.toggle();redraw() }
    func step(_ offset: Int) { previewOnLaunch=false;studio.stepFrame(offset);redraw() }
    func redraw() {
        lastTime=0
        isPaused=studio.paused
        onUpdate?()
        draw()
    }
    private func input(_ event:NSEvent, click:Bool) {
        let point = convert(event.locationInWindow, from:nil)
        guard bounds.contains(point),point.y>83,point.y<bounds.height-36 else { return }
        if previewOnLaunch && !studio.paused {
            if initialPoint==nil {initialPoint=point}
            let localDelta=hypot(point.x-(initialPoint?.x ?? point.x),point.y-(initialPoint?.y ?? point.y))
            travel=max(localDelta,travel+hypot(event.deltaX,event.deltaY))
        }
        if studio.automatic && (click || (previewOnLaunch && travel>9)) { startFollowing() }
        guard !studio.automatic else { return }
        studio.point(V2(Float(point.x),Float(bounds.height-point.y)))
    }
    override func mouseDown(with event:NSEvent) { input(event,click:true) }
    override func mouseDragged(with event:NSEvent) { input(event,click:true) }
    override func mouseMoved(with event:NSEvent) { input(event,click:false) }
    override func mouseExited(with event:NSEvent) { studio.leave() }
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 49: togglePause()
        case 123: step(-1)
        case 124: step(1)
        case 53: if !studio.automatic || studio.paused { startDemo() } else { super.keyDown(with:event) }
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "m":startFollowing()
            case "d","r":startDemo()
            case "1":setCompact(true)
            case "2":setCompact(false)
            default:super.keyDown(with:event)
            }
        }
    }
    override func setFrameSize(_ newSize:NSSize) {
        super.setFrameSize(newSize)
        guard newSize.width>0 && newSize.height>0 else { return }
        studio.size=V2(Float(newSize.width),Float(newSize.height))
        if studio.paused {
            DispatchQueue.main.async { [weak self] in self?.draw() }
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let window, bounds.width>0, bounds.height>0 else { return }
        let now=CACurrentMediaTime()
        let elapsed=lastTime>0 ? now-lastTime : 0
        lastTime=now
        studio.size=V2(Float(bounds.width),Float(bounds.height))
        studio.advance(seconds:elapsed)
        let shot=studio.current()
        if currentAction != studio.action {
            currentAction=studio.action
            onUpdate?()
        }
        let compact = shot.scale*Float(bounds.height)<25
        let pixelLimit:CGFloat = compact ? 2200 : 1240
        let factor=min(window.backingScaleFactor,pixelLimit/max(bounds.width,bounds.height))
        let target=CGSize(width:(bounds.width*factor).rounded(),height:(bounds.height*factor).rounded())
        if drawableSize != target { drawableSize=target }
        guard let drawable=currentDrawable else { return }
        do {
            let quality = compact ? (factor>1.4 ? 1 : 2) : 0
            try painter.present(shot,on:drawable,quality:quality,completed:onGPUFrame)
        } catch {
            isPaused=true
            NSApp.presentError(error)
        }
    }
}
