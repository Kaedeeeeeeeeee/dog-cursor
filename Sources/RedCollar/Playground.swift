import AppKit
import MetalKit
import RedCollarKit

enum Command: Int, CaseIterable {
    case follow, demo, portrait, sit, rest, handshake, throwBall, compact, lifeSize, pause, previous, next, replay, zoomIn, zoomOut
    var shortcut: (String,String) {
        switch self {
        case .follow: return ("跟随鼠标","m")
        case .throwBall: return ("抛出网球","f")
        case .demo: return ("自动演示","d")
        case .portrait: return ("近看并回正","3")
        case .sit: return ("歪头坐姿","4")
        case .rest: return ("侧躺回望","5")
        case .handshake: return ("和豆豆握手","6")
        case .compact: return ("光标大小","1")
        case .lifeSize: return ("放大全身","2")
        case .pause: return ("暂停或继续"," ")
        case .previous: return ("上一帧或向左旋转","\u{F702}")
        case .next: return ("下一帧或向右旋转","\u{F703}")
        case .replay: return ("重新演示","r")
        case .zoomIn: return ("拉近","=")
        case .zoomOut: return ("拉远","-")
        }
    }
}

/// All events arrive on this view's local tracking area. The OS cursor and
/// events outside the window are untouched.
final class Playground: MTKView {
    let session: PortraitSession
    let artist: Artist
    let cursors: TennisCursor?
    private var cursor: NSCursor?
    private var suspended = false
    var onChange: (() -> Void)?
    var onFrame: ((Double) -> Void)?
    private var tracking: NSTrackingArea?
    private var initial = true
    private var firstPoint: NSPoint?
    private var lastDrag: NSPoint?
    private var moved = false
    private var lastTime: CFTimeInterval = 0
    private var label = ""

    init(_ artist: Artist) {
        self.artist = artist
        cursors = TennisCursor(artist:artist)
        session = PortraitSession(model:artist.model)
        super.init(frame:.zero,device:artist.device)
        colorPixelFormat = .bgra8Unorm
        (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name:CGColorSpace.sRGB)
        enableSetNeedsDisplay = false
        preferredFramesPerSecond = 60
        autoResizeDrawable = false
        framebufferOnly = true
        setAccessibilityLabel(artist.model == .tennis ? "豆豆的活动区域。移动网球、轻点扑球、拖动后松开抛球。近看时拖动旋转。" : "\(artist.model.displayName)的活动区域。跟随模式下移动鼠标，近看模式下拖动旋转。")
    }
    required init(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    var playRect: NSRect {
        let top=CGFloat(session.playTop), bottom=CGFloat(session.playBottom)
        return NSRect(x:bounds.minX,y:bounds.minY+bottom,width:bounds.width,
                      height:max(0,bounds.height-top-bottom)).intersection(visibleRect)
    }
    var localCursor: NSCursor? {
        guard !suspended, window?.isKeyWindow==true, !isHiddenOrHasHiddenAncestor,
              !playRect.isEmpty else { return nil }
        return cursors?.cursor(session)
    }
    private func updateCursor(force: Bool = false) {
        guard cursors != nil else { return }
        let next=localCursor
        if force || next !== cursor {
            cursor=next
            window?.invalidateCursorRects(for:self)
        }
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        if let current=localCursor { addCursorRect(playRect,cursor:current) }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard session.model == .tennis else { return }
        let center=NotificationCenter.default
        center.removeObserver(self,name:NSWindow.didResignKeyNotification,object:nil)
        center.removeObserver(self,name:NSWindow.didBecomeKeyNotification,object:nil)
        center.removeObserver(self,name:NSWindow.willCloseNotification,object:nil)
        center.removeObserver(self,name:NSApplication.didResignActiveNotification,object:nil)
        center.removeObserver(self,name:NSApplication.didBecomeActiveNotification,object:nil)
        guard let window else { suspendPlay(); return }
        for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
            center.addObserver(self,selector:#selector(suspendPlay),name:name,object:window)
        }
        center.addObserver(self,selector:#selector(resumePlay),name:NSWindow.didBecomeKeyNotification,object:window)
        center.addObserver(self,selector:#selector(suspendPlay),name:NSApplication.didResignActiveNotification,object:nil)
        center.addObserver(self,selector:#selector(resumePlay),name:NSApplication.didBecomeActiveNotification,object:nil)
        suspended=false
        updateCursor(force:true)
    }
    @objc private func suspendPlay() {
        suspended=true
        losePointer()
        updateCursor(force:true)
    }
    @objc private func resumePlay() {
        suspended=false
        updateCursor(force:true)
    }
    private func losePointer() {
        lastDrag=nil
        firstPoint=nil
        moved=false
        session.leave()
        updateCursor()
    }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        var options:NSTrackingArea.Options=[.activeInKeyWindow,.mouseMoved,
                                            .mouseEnteredAndExited,.enabledDuringMouseDrag]
        let tennis=session.model == .tennis
        if !tennis {options.insert(.inVisibleRect)}
        let a = NSTrackingArea(rect:tennis ? playRect : .zero,options:options,owner:self,userInfo:nil)
        addTrackingArea(a)
        tracking = a
        super.updateTrackingAreas()
        updateCursor(force:true)
    }

    func perform(_ command: Command) {
        if session.model == .tennis && lastDrag != nil { losePointer() }
        switch command {
        case .throwBall:
            guard session.model == .tennis else { return }
            session.quickThrow()
        case .follow: session.follow()
        case .demo,.replay: session.replay()
        case .portrait: session.inspect()
        case .sit: session.inspect(.seated)
        case .rest: session.inspect(.resting)
        case .handshake:
            guard session.model.isDoudou else { return }
            session.offerPaw()
        case .compact: session.small(true)
        case .lifeSize: session.small(false)
        case .pause: session.pause()
        case .previous: session.step(-1)
        case .next: session.step(1)
        case .zoomIn,.zoomOut:
            if session.mode != .portrait { session.inspect() }
            session.zoom(command == .zoomIn ? 0.092 : -0.092)
        }
        initial = false
        window?.makeFirstResponder(self)
        refresh()
    }
    func refresh() {
        updateCursor()
        isPaused = session.paused
        lastTime = 0
        onChange?()
        draw()
    }

    private func position(_ event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow,from:nil)
        return NSPoint(x:p.x,y:bounds.height-p.y)
    }
    private func contains(_ p:NSPoint) -> Bool {
        if session.model == .tennis {
            return !suspended && playRect.contains(NSPoint(x:p.x,y:bounds.height-p.y))
        }
        return p.y>41 && p.y<bounds.height-81 && p.x>=0 && p.x<=bounds.width
    }
    private func aim(_ p: NSPoint) {
        guard contains(p) else { return }
        session.point(SIMD2(Float(p.x),Float(p.y)))
    }
    override func mouseMoved(with event: NSEvent) {
        let p = position(event)
        guard contains(p) else { losePointer(); return }
        if initial && !session.paused {
            if let firstPoint {
                if hypot(p.x-firstPoint.x,p.y-firstPoint.y)>10 { perform(.follow) }
            } else { firstPoint=p }
        }
        if session.mode != .demo { aim(p) }
    }
    override func mouseDown(with event: NSEvent) {
        let p = position(event)
        guard contains(p) else { losePointer(); return }
        if session.mode == .demo { perform(.follow) }
        lastDrag = p
        moved = false
        aim(p)
        session.beginBall(at:SIMD2(Float(p.x),Float(p.y)))
        updateCursor()
    }
    override func mouseDragged(with event: NSEvent) {
        let p = position(event)
        if session.model == .tennis {
            guard lastDrag != nil, contains(p) else { losePointer(); return }
        }
        moved = true
        if session.mode == .portrait {
            if let a = lastDrag {
                session.orbit(SIMD2(Float(p.x-a.x),Float(p.y-a.y)))
                if session.paused { draw() }
            }
            lastDrag = p
        } else {
            if session.mode == .demo { perform(.follow) }
            aim(p)
        }
    }
    override func mouseUp(with event: NSEvent) {
        let p = position(event)
        guard lastDrag != nil && contains(p) else { losePointer(); return }
        if session.model == .tennis && session.mode == .follow {
            session.releaseBall(at:SIMD2(Float(p.x),Float(p.y)))
        } else if !moved { session.react() }
        lastDrag = nil
        updateCursor()
    }
    override func mouseExited(with event: NSEvent) { losePointer() }
    override func scrollWheel(with event: NSEvent) {
        guard session.mode == .portrait else { return }
        session.zoom(Float(event.scrollingDeltaY)*(event.hasPreciseScrollingDeltas ? 0.008 : 0.076))
        if session.paused { draw() }
    }
    override func magnify(with event: NSEvent) {
        if session.mode != .portrait { perform(.portrait) }
        session.zoom(Float(event.magnification))
        if session.paused { draw() }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { perform(.demo); return }
        let key = event.charactersIgnoringModifiers?.lowercased()
        if let command = Command.allCases.first(where:{ $0.shortcut.1 == key }) {
            perform(command)
        } else { super.keyDown(with:event) }
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width>0 && newSize.height>0 {
            session.size = SIMD2(Float(newSize.width),Float(newSize.height))
            if session.paused {
                DispatchQueue.main.async { [weak self] in self?.draw() }
            }
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let window, bounds.width>0, bounds.height>0 else { return }
        let now = CACurrentMediaTime()
        session.advance(seconds:lastTime>0 ? now-lastTime : 0)
        lastTime = now
        let scene = session.frame()
        updateCursor()
        if session.label != label {
            label = session.label
            onChange?()
        }
        let factor = min(window.backingScaleFactor,2240/max(bounds.width,bounds.height))
        let pixels = NSSize(width:round(bounds.width*factor),height:round(bounds.height*factor))
        if drawableSize != pixels { drawableSize = pixels }
        guard let drawable = currentDrawable else { return }
        do { try artist.present(scene,on:drawable,complete:onFrame) }
        catch { isPaused = true; NSApp.presentError(error) }
    }
}
