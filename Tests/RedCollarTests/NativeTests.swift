import AppKit
import XCTest
import RedCollarKit
@testable import RedCollar

final class NativeTests: XCTestCase {
    func testMetalBlinkOccludesBothHighlights() throws {
        try verifyBlink(.redCollar)
    }

    func testDoudouBlinkAndReopen() throws {
        try verifyBlink(.doudou)
    }

    private func verifyBlink(_ model: PortraitModel) throws {
        let artist = try Artist(model:model)
        let width = 640, height = 560
        func draw(_ closure: Float) throws -> Data {
            var face = PortraitFrame.study("front")
            face.actor.blink = closure
            return try artist.render(face,width:width,height:height,quality:1)
        }
        let open = try draw(0)
        let middle = try draw(0.5)
        let shut = try draw(1)
        let reopened = try draw(0)
        XCTAssertEqual(open.count,width*height*4)
        XCTAssertEqual(open.count,reopened.count)
        // Repeat renders may resolve a few subpixel hair samples differently.
        // Measure both average disagreement and large channel changes.
        var total = 0, outliers = 0, worst = 0
        open.withUnsafeBytes { a in
            reopened.withUnsafeBytes { b in
                for i in 0..<min(a.count,b.count) {
                    let d = abs(Int(a[i])-Int(b[i]))
                    total += d
                    worst = max(worst,d)
                    if d>8 { outliers+=1 }
                }
            }
        }
        let average = Double(total)/Double(open.count)
        print("Blink reopen mean channel delta",average,"outliers",outliers,"maximum",worst)
        XCTAssertLessThan(average,0.001)
        XCTAssertLessThan(outliers,open.count/100_000)
        let centres = model == .doudou ? [SIMD2(264,253),SIMD2(378,222)] : [SIMD2(239,240),SIMD2(390,207)]
        for c in centres {
            var covered = 0, moving = 0, mid = 0
            for y in (c.y-32)...(c.y+32) {
                for x in (c.x-32)...(c.x+32) {
                    let i = (y*width+x)*4
                    let delta = Int(open[i])-Int(shut[i])
                    if delta>99 { covered += 1 }
                    if abs(delta)>10 { moving += 1 }
                    if abs(Int(middle[i])-Int(shut[i]))>10 { mid += 1 }
                }
            }
            XCTAssertGreaterThan(covered,1)
            XCTAssertGreaterThan(moving,170)
            XCTAssertGreaterThan(mid,90)
        }
    }

    /// Real AppKit controls and synthetic local NSEvent delivery, including
    /// the interactive orbit. This does not move the Mac's physical pointer.
    @MainActor
    func testNativeActions() async throws {
        try verifyNativeActions(.redCollar)
    }

    @MainActor
    func testDoudouWindowAndHandshake() async throws {
        try verifyNativeActions(.doudou)
    }

    @MainActor
    private func verifyNativeActions(_ model: PortraitModel) throws {
        _ = NSApplication.shared
        let artist = try Artist(model:model)
        let view = WindowContent(artist)
        let w = NSWindow(contentRect:view.frame,styleMask:[.titled,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.titlebarSeparatorStyle = .none
        w.contentView = view
        w.acceptsMouseMovedEvents = true
        w.makeFirstResponder(view.canvas)
        view.layoutSubtreeIfNeeded()
        defer { w.close() }
        let canvas = view.canvas
        let session = canvas.session
        func controls(_ v: NSView) -> [NSButton] {
            if let b = v as? NSButton { return [b] }
            return v.subviews.flatMap(controls)
        }
        let buttons = controls(view)
        func click(_ name: String) throws {
            let button = try XCTUnwrap(buttons.first { $0.title == name || ($0.toolTip ?? "").hasPrefix(name) })
            button.performClick(nil)
        }
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:view.bounds.height-y),modifierFlags:[],
                                            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,
                                            context:nil,eventNumber:2,clickCount:1,pressure:1))
        }
        func key(_ key: String) throws {
            let e = try XCTUnwrap(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,
                                                   context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:0))
            canvas.keyDown(with:e)
        }
        func capture(_ name: String) throws {
            guard let dir = ProcessInfo.processInfo.environment[model == .doudou ? "DOUDOU_QA" : "RED_COLLAR_QA"] else { return }
            view.sync()
            view.layoutSubtreeIfNeeded()
            let folder = URL(fileURLWithPath:dir)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let url = folder.appendingPathComponent(name+".png")
            let width = Int(view.bounds.width), height = Int(view.bounds.height)
            let pixels = try artist.render(session.frame(),width:width,height:height,quality:0)
            try Artist.save(pixels,width:width,height:height,to:url)
            let scene = NSImageView(frame:canvas.frame)
            scene.image = NSImage(contentsOf:url)
            canvas.isHidden = true
            view.addSubview(scene,positioned:.below,relativeTo:canvas)
            defer { scene.removeFromSuperview(); canvas.isHidden=false }
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in:view.bounds))
            view.cacheDisplay(in:view.bounds,to:rep)
            let data = try XCTUnwrap(rep.representation(using:.png,properties:[:]))
            try data.write(to:url,options:.atomic)
        }
        let poses = try XCTUnwrap(view.subviews.compactMap { $0 as? NSSegmentedControl }.first)
        XCTAssertEqual(poses.segmentCount,3)
        XCTAssertTrue(poses.isHidden)
        XCTAssertEqual(buttons.count,model == .doudou ? 7 : 6)
        XCTAssertEqual(session.model,model)
        let labels = view.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
        XCTAssertTrue(labels.contains(model.displayName))
        XCTAssertEqual(session.mode,.demo)
        try capture("window")
        canvas.mouseMoved(with:try mouse(.mouseMoved,240,140))
        canvas.mouseMoved(with:try mouse(.mouseMoved,240,148))
        XCTAssertEqual(session.mode,.demo)
        canvas.mouseMoved(with:try mouse(.mouseMoved,271,164))
        XCTAssertEqual(session.mode,.follow)
        try click("自动演示")
        canvas.mouseMoved(with:try mouse(.mouseMoved,789,244))
        XCTAssertEqual(session.mode,.demo)
        try click("暂停")
        let tick=session.tick
        session.advance(seconds:0.1)
        XCTAssertEqual(tick,session.tick)
        try key("\u{F703}")
        XCTAssertEqual(session.tick,tick+2)
        try click("继续")
        try click("近看")
        XCTAssertEqual(session.mode,.portrait)
        canvas.mouseDown(with:try mouse(.leftMouseDown,388,252))
        canvas.mouseDragged(with:try mouse(.leftMouseDragged,231,273))
        canvas.mouseUp(with:try mouse(.leftMouseUp,231,273))
        XCTAssertGreaterThan(session.inspectionAngle,1.10)
        canvas.mouseMoved(with:try mouse(.mouseMoved,115,258))
        for _ in 0..<17 { session.advance(seconds:1/60) }
        XCTAssertGreaterThan(session.frame().actor.glance.x,0.07)
        try capture("window-orbit")
        XCTAssertFalse(poses.isHidden)
        let root = try XCTUnwrap(view.superview)
        let center = poses.convert(NSPoint(x:poses.bounds.midX,y:poses.bounds.midY),to:root.superview)
        let hit = try XCTUnwrap(root.hitTest(center))
        XCTAssertTrue(hit === poses || hit.isDescendant(of:poses),"covered by \(type(of:hit))")
        poses.selectedSegment = 1
        XCTAssertTrue(poses.sendAction(poses.action,to:poses.target))
        XCTAssertEqual(session.pose,.seated)
        try capture("window-sit")
        if model == .doudou {
            try click("握手")
            XCTAssertTrue(session.offeringPaw)
            for _ in 0..<82 { session.advance(seconds:1/60) }
            XCTAssertGreaterThan(session.frame().actor.paws[0].y,0.76)
            try capture("window-paw")
            for _ in 0..<92 { session.advance(seconds:1/60) }
            XCTAssertFalse(session.offeringPaw)
            canvas.mouseDown(with:try mouse(.leftMouseDown,410,282))
            canvas.mouseUp(with:try mouse(.leftMouseUp,410,282))
            XCTAssertTrue(session.offeringPaw)
        }
        try key("5")
        XCTAssertEqual(session.pose,.resting)
        XCTAssertEqual(poses.selectedSegment,2)
        try capture("window-rest")
        try key("4")
        XCTAssertEqual(session.pose,.seated)
        try key("3")
        XCTAssertEqual(session.pose,.face)
        XCTAssertEqual(session.inspectionAngle,0)
        try key("=")
        XCTAssertGreaterThan(session.inspectionZoom,1)
        try key("2")
        XCTAssertEqual(session.mode,.follow)
        XCTAssertTrue(poses.isHidden)
        try click("光标大小")
        XCTAssertTrue(session.compact)
        XCTAssertEqual(session.frame().scale*session.size.y,Showcase.compactPoints,accuracy:0.001)
        try capture("window-small")
        try click("暂停")
        try click("放大全身")
        XCTAssertFalse(session.compact)
        XCTAssertGreaterThan(session.frame().scale*session.size.y,70)
        try click("继续")
        try click("跟随鼠标")
        canvas.mouseMoved(with:try mouse(.mouseMoved,31,290))
        for _ in 0..<197 { session.advance(seconds:1/60) }
        let left = session.frame()
        try capture("window-follow")
        XCTAssertLessThan(left.anchor.x,0.38)
        canvas.mouseDragged(with:try mouse(.leftMouseDragged,1006,443))
        for _ in 0..<210 { session.advance(seconds:1/60) }
        XCTAssertGreaterThan(session.frame().anchor.x,0.621)
        try click("重新演示")
        XCTAssertEqual(session.mode,.demo)
        canvas.mouseDown(with:try mouse(.leftMouseDown,527,312))
        XCTAssertEqual(session.mode,.follow)
        try key("d")
        XCTAssertEqual(session.mode,.demo)
        w.setContentSize(NSSize(width:604,height:436))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(session.size.x,604)
        XCTAssertTrue(buttons.allSatisfy { view.bounds.contains($0.convert($0.bounds,to:view)) })
        try capture("window-min")
        try key("5")
        try capture("window-min-rest")
        if model == .doudou {
            try key("6")
            XCTAssertTrue(session.offeringPaw)
            for _ in 0..<88 { session.advance(seconds:1/60) }
            try capture("window-min-paw")
            try key("4")
            XCTAssertFalse(session.offeringPaw)
            try capture("window-min-sit")
        }
        XCTAssertTrue(view.bounds.contains(poses.frame))
    }
}
