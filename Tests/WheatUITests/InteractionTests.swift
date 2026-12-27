import AppKit
import XCTest
import WheatKit
@testable import Wheat

final class InteractionTests: XCTestCase {
    @MainActor
    func testNativePreview() async throws {
        _ = NSApplication.shared
        let painter=try Painter()
        let studio=StudioView(painter:painter)
        let box=NSWindow(contentRect:studio.frame,styleMask:[.titled,.resizable,.fullSizeContentView],
                         backing:.buffered,defer:false)
        box.appearance=NSAppearance(named:.aqua)
        box.isReleasedWhenClosed=false
        box.titlebarAppearsTransparent=true
        box.contentView=studio
        box.acceptsMouseMovedEvents=true
        box.makeFirstResponder(studio.canvas)
        studio.layoutSubtreeIfNeeded()
        let view=studio.canvas, model=view.studio
        func buttons(_ node:NSView) -> [NSButton] {
            (node as? NSButton).map { [$0] } ?? node.subviews.flatMap(buttons)
        }
        let controls=buttons(studio)
        func press(_ title:String) throws {
            let choice=try XCTUnwrap(controls.first(where:{$0.title==title || $0.toolTip?.hasPrefix(title)==true}))
            choice.performClick(nil)
        }
        func local(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:studio.bounds.height-y),
                                              modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                              windowNumber:box.windowNumber,context:nil,eventNumber:1,
                                              clickCount:1,pressure:1))
        }
        // AppKit can draw its controls without screen recording. The Metal-backed
        // view is drawn into a readback texture, then placed back below them.
        func capture(_ file:String) throws {
            guard let root=ProcessInfo.processInfo.environment["WHEAT_QA"] else {return}
            studio.layoutSubtreeIfNeeded()
            let w=Int(studio.bounds.width), h=Int(studio.bounds.height)
            let image=try painter.render(model.current(),width:w,height:h,quality:2)
            let url=URL(fileURLWithPath:root).appendingPathComponent(file+".png")
            try Painter.savePNG(image,width:w,height:h,to:url)
            let background=NSImageView(frame:view.bounds)
            background.image=NSImage(contentsOf:url)
            view.isHidden=true
            studio.addSubview(background,positioned:.below,relativeTo:view)
            defer { background.removeFromSuperview();view.isHidden=false }
            studio.layoutSubtreeIfNeeded()
            let rep=try XCTUnwrap(studio.bitmapImageRepForCachingDisplay(in:studio.bounds))
            studio.cacheDisplay(in:studio.bounds,to:rep)
            let data=try XCTUnwrap(rep.representation(using:.png,properties:[:]))
            try data.write(to:url,options:.atomic)
        }
        XCTAssertEqual(controls.count,6)
        XCTAssertTrue(model.automatic)
        try capture("Window")
        view.mouseMoved(with:try local(.mouseMoved,416,226))
        view.mouseMoved(with:try local(.mouseMoved,486,224))
        XCTAssertFalse(model.automatic)
        try press("自动演示")
        view.mouseMoved(with:try local(.mouseMoved,616,204))
        XCTAssertTrue(model.automatic)
        try press("暂停")
        XCTAssertTrue(model.paused)
        let frozen=model.current()
        model.advance(seconds:0.05)
        XCTAssertEqual(frozen.pose.time,model.current().pose.time)
        view.step(1)
        XCTAssertEqual(model.current().pose.time,frozen.pose.time+1/60,accuracy:0.0001)
        try press("光标大小")
        XCTAssertTrue(model.compact)
        XCTAssertEqual(model.current().scale*model.size.y,13,accuracy:0.001)
        try capture("Window-small")
        try press("继续")
        XCTAssertFalse(model.paused)
        try press("放大")
        try press("跟随鼠标")
        XCTAssertFalse(model.automatic)
        view.isPaused=true
        view.mouseMoved(with:try local(.mouseMoved,128,344))
        let start=model.current().dog
        var maxSpeed:Float=0
        for _ in 0..<150 {
            model.advance(seconds:1/60)
            maxSpeed=max(maxSpeed,model.live.speed)
        }
        let left=model.current().dog
        print("Manual stage",start,"→",left,"peak",maxSpeed)
        // The nose stops short of the pointer by the same radius used by the motor.
        let displacement = (start.x-left.x)*model.size.y
        let separation = (left.x*model.size.y-128)/(model.current().scale*model.size.y)
        XCTAssertGreaterThan(displacement,120)
        XCTAssertGreaterThan(separation,1.85)
        XCTAssertLessThanOrEqual(separation,Motion.homeRadius+0.01)
        XCTAssertLessThan(model.live.speed,0.03)
        try capture("Window-live")
        try press("暂停")
        let frozenTime=model.live.pose.time
        try press("光标大小")
        XCTAssertEqual(model.current().scale*model.size.y,Studio.compactPoints,accuracy:0.001)
        try press("放大")
        XCTAssertGreaterThan(model.current().scale*model.size.y,70)
        XCTAssertEqual(model.live.pose.time,frozenTime)
        try press("继续")
        view.isPaused=true
        view.mouseDragged(with:try local(.leftMouseDragged,855,272))
        for _ in 0..<170 {model.advance(seconds:1/60)}
        XCTAssertGreaterThan(model.current().dog.x,left.x+0.45)
        try press("自动演示")
        XCTAssertTrue(model.automatic)
        try press("重新演示")
        view.mouseDown(with:try local(.leftMouseDown,722,365))
        XCTAssertFalse(model.automatic)
        try press("自动演示")
        box.setContentSize(NSSize(width:625,height:438))
        studio.layoutSubtreeIfNeeded()
        try capture("Window-min")
        XCTAssertEqual(model.size.x,625)
        XCTAssertTrue(controls.allSatisfy { studio.bounds.contains($0.convert($0.bounds,to:studio)) })
        box.close()
    }
}
