import AppKit
import XCTest
import simd
@testable import RedCollarKit
@testable import RedCollar

/// Use real local pointer events but never move the user's mouse. The key
/// transition is controlled so this test also runs with an inactive test host.
@MainActor private final class LocalCourtWindow: NSWindow {
    var focused = true
    override var isKeyWindow: Bool { focused }
    func focus(_ active: Bool) {
        focused=active
        let name=active ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification
        NotificationCenter.default.post(name:name,object:self)
    }
}

final class TennisInputTests: XCTestCase {
    @MainActor func testDoudouCursorLaunchesTennisWithoutArguments() async {
        let model = AppDelegate.launchModel(bundleID: "com.kaede.doudoucursor", arguments: [])
        XCTAssertEqual(model, .tennis)
        XCTAssertEqual(model.displayName, "豆豆")
        XCTAssertTrue(PortraitSession(model: model).canThrow)
        XCTAssertEqual(AppDelegate.launchModel(bundleID: "local.dogcursor.DoudouPlay", arguments: []), .tennis)
        XCTAssertEqual(AppDelegate.launchModel(bundleID: "local.dogcursor.Doudou", arguments: []), .doudou)
        XCTAssertEqual(AppDelegate.launchModel(bundleID: "local.dogcursor.RedCollar", arguments: []), .redCollar)
    }

    @MainActor func testCursorBoundsGesturesRestorationAndShortcuts() async throws {
        _ = NSApplication.shared
        let artist = try Artist(model:.tennis)
        let view=WindowContent(artist)
        let w=LocalCourtWindow(contentRect:view.frame,styleMask:[.titled,.resizable,.fullSizeContentView],
                               backing:.buffered,defer:false)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent=true
        w.isReleasedWhenClosed=false
        w.contentView=view
        view.layoutSubtreeIfNeeded()
        let canvas=view.canvas, s=canvas.session
        w.makeFirstResponder(canvas)
        defer{w.close()}
        func event(_ type:NSEvent.EventType, _ x:CGFloat, _ y:CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:view.bounds.height-y),
                                              modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                              windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1))
        }
        func key(_ name:String) throws {
            canvas.keyDown(with:try XCTUnwrap(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],
                                timestamp:0,windowNumber:w.windowNumber,context:nil,characters:name,
                                charactersIgnoringModifiers:name,isARepeat:false,keyCode:0)))
        }
        func buttons(_ v:NSView) -> [NSButton] {
            if let button=v as? NSButton { return [button] }
            return v.subviews.flatMap(buttons)
        }
        func click(_ label:String) throws {
            let button=try XCTUnwrap(buttons(view).first{$0.title==label || $0.toolTip?.hasPrefix(label)==true})
            XCTAssertTrue(button.isEnabled)
            button.performClick(nil)
        }
        func capture(_ name:String) throws {
            guard let folder=ProcessInfo.processInfo.environment["TENNIS_QA"] else {return}
            view.sync()
            view.layoutSubtreeIfNeeded()
            let path=URL(fileURLWithPath:folder).appendingPathComponent(name+".png")
            let width=Int(view.bounds.width),height=Int(view.bounds.height)
            let data=try artist.render(s.frame(),width:width,height:height,quality:0)
            try Artist.save(data,width:width,height:height,to:path)
            let scene=NSImageView(frame:canvas.frame)
            scene.image=NSImage(contentsOf:path)
            view.addSubview(scene,positioned:.below,relativeTo:canvas)
            canvas.isHidden=true
            defer{canvas.isHidden=false;scene.removeFromSuperview()}
            let rep=try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in:view.bounds))
            view.cacheDisplay(in:view.bounds,to:rep)
            try XCTUnwrap(rep.representation(using:.png,properties:[:])).write(to:path)
        }
        func advance(_ seconds:Double) {
            for _ in 0..<Int((120*seconds).rounded()) { s.advance(seconds:1/120.0) }
        }
        let glyph=try XCTUnwrap(canvas.cursors)
        for cursor in [glyph.ball,glyph.small,glyph.target] {
            XCTAssertEqual(cursor.hotSpot.x,cursor.image.size.width/2)
            XCTAssertEqual(cursor.hotSpot.y,cursor.image.size.height/2)
            XCTAssertEqual(cursor.image.representations.count,2)
        }
        XCTAssertEqual(glyph.ball.image.size.width,34)
        XCTAssertEqual(glyph.small.image.size.width,16)
        canvas.updateTrackingAreas()
        XCTAssertEqual(canvas.playRect,NSRect(x:0,y:82,width:1040,height:564))
        XCTAssertTrue(canvas.trackingAreas.contains{$0.rect==canvas.playRect})
        XCTAssertFalse(canvas.playRect.contains(NSPoint(x:120,y:28)))
        XCTAssertFalse(canvas.playRect.contains(NSPoint(x:130,y:683)))
        XCTAssertEqual(buttons(view).count,8)
        try capture("window-demo")
        try click("玩网球")
        XCTAssertEqual(s.mode,.follow)
        XCTAssertTrue(canvas.localCursor===glyph.ball)
        canvas.resetCursorRects()
        canvas.mouseDown(with:try event(.leftMouseDown,253,53))
        canvas.mouseDragged(with:try event(.leftMouseDragged,726,553))
        XCTAssertTrue(canvas.localCursor===glyph.target)
        XCTAssertEqual(s.rally,.aiming)
        XCTAssertEqual(s.frame().ball?.guide.count,13)
        canvas.mouseDragged(with:try event(.leftMouseDragged,726,631))
        canvas.mouseUp(with:try event(.leftMouseUp,726,553))
        XCTAssertEqual(s.rally,.watching)
        XCTAssertTrue(canvas.localCursor===glyph.ball)
        canvas.mouseDown(with:try event(.leftMouseDown,308,197))
        canvas.mouseDragged(with:try event(.leftMouseDragged,726,515))
        canvas.mouseExited(with:try event(.mouseMoved,1053,206))
        XCTAssertEqual(s.rally,.watching)
        canvas.mouseDown(with:try event(.leftMouseDown,308,197))
        canvas.mouseDragged(with:try event(.leftMouseDragged,726,515))
        w.focus(false)
        XCTAssertNil(canvas.localCursor)
        XCTAssertEqual(s.rally,.watching)
        canvas.mouseUp(with:try event(.leftMouseUp,726,515))
        w.focus(true)
        XCTAssertTrue(canvas.localCursor===glyph.ball)
        XCTAssertEqual(s.rally,.watching)
        NotificationCenter.default.post(name:NSApplication.didResignActiveNotification,object:NSApp)
        XCTAssertNil(canvas.localCursor)
        NotificationCenter.default.post(name:NSApplication.didBecomeActiveNotification,object:NSApp)
        XCTAssertTrue(canvas.localCursor===glyph.ball)
        canvas.mouseDown(with:try event(.leftMouseDown,352,24))
        XCTAssertEqual(s.rally,.watching)
        canvas.mouseDown(with:try event(.leftMouseDown,149,267))
        canvas.mouseDragged(with:try event(.leftMouseDragged,931,453))
        advance(0.23)
        try capture("window-aim")
        canvas.mouseUp(with:try event(.leftMouseUp,931,453))
        XCTAssertEqual(s.rally,.chasing)
        advance(0.61)
        try capture("window-flight")
        try key(" ")
        let frozen=s.frame().ball?.point
        advance(0.37)
        XCTAssertEqual(s.frame().ball?.point,frozen)
        try key(" ")
        for _ in 0..<770 where s.rally != .carrying {advance(1/120.0)}
        XCTAssertEqual(s.rally,.carrying)
        try capture("window-fetch")
        canvas.mouseDown(with:try event(.leftMouseDown,132,445))
        canvas.mouseUp(with:try event(.leftMouseUp,132,445))
        advance(9)
        XCTAssertEqual(s.rally,.watching)
        view.sync()
        try click("抛球")
        XCTAssertEqual(s.rally,.chasing)
        try key("m")
        try click("握手")
        advance(1.51)
        XCTAssertTrue(s.offeringPaw)
        XCTAssertGreaterThan(s.frame().actor.paws[0].y,0.817)
        XCTAssertTrue(canvas.localCursor===glyph.ball)
        try capture("window-handshake")
        try key("3")
        canvas.mouseDown(with:try event(.leftMouseDown,419,163))
        canvas.mouseDragged(with:try event(.leftMouseDragged,277,184))
        canvas.mouseUp(with:try event(.leftMouseUp,277,184))
        XCTAssertGreaterThan(s.inspectionAngle,1.10)
        XCTAssertNil(s.rally)
        try key("4")
        canvas.mouseDown(with:try event(.leftMouseDown,315,311))
        canvas.mouseUp(with:try event(.leftMouseUp,315,311))
        XCTAssertTrue(s.offeringPaw)
        try key("5")
        XCTAssertEqual(s.pose,.resting)
        try key("1")
        XCTAssertTrue(s.compact)
        XCTAssertTrue(canvas.localCursor===glyph.small)
        XCTAssertEqual(s.frame().scale*s.size.y,9.7,accuracy:0.0001)
        try key("f")
        XCTAssertEqual(s.rally,.chasing)
        advance(0.671)
        try capture("window-tiny")
        try key("d")
        XCTAssertEqual(s.mode,.demo)
        try key("2")
        w.setContentSize(NSSize(width:604,height:436))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(canvas.playRect,NSRect(x:0,y:82,width:604,height:306))
        XCTAssertTrue(buttons(view).allSatisfy{view.bounds.contains($0.convert($0.bounds,to:view))})
        try capture("window-min")
        try key("6")
        advance(1.34)
        try capture("window-min-paw")
        try key("m")
        canvas.mouseDown(with:try event(.leftMouseDown,543,213))
        canvas.mouseUp(with:try event(.leftMouseUp,543,213))
        XCTAssertEqual(s.rally,.chasing)
        for _ in 0..<539 where s.rally != .springing {advance(1/120.0)}
        XCTAssertEqual(s.rally,.springing)
        advance(0.56)
        try capture("window-min-pounce")
        w.focus(false)
        XCTAssertNil(canvas.localCursor)
        print("AppKit verified centred 34/16 pt ball and target, local play bounds, exits, cancellation, app and window focus, pause, click, throw, redirect, portrait and handshake")
    }
}
