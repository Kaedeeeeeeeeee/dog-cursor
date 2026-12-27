import AppKit
import XCTest
import simd
@testable import RedCollarKit
@testable import RedCollar

final class DesktopTests: XCTestCase {
    private let work = CGRect(x: -1400, y: -710, width: 1400, height: 840)
    private let middle = CGPoint(x: -700.25, y: -330.5)

    @MainActor func testOnlyCursorEditionStartsOnDesktop() async {
        for id in ["com.kaede.doudoucursor", "local.dogcursor.DoudouCursor"] {
            XCTAssertTrue(AppDelegate.usesDesktop(bundleID: id, arguments: []))
            XCTAssertEqual(AppDelegate.launchModel(bundleID: id, arguments: []), .tennis)
        }
        for id in ["local.dogcursor.DoudouPlay", "local.dogcursor.RedCollar", "local.dogcursor.Doudou"] {
            XCTAssertFalse(AppDelegate.usesDesktop(bundleID: id, arguments: []))
        }
        XCTAssertFalse(AppDelegate.usesDesktop(bundleID: nil, arguments: ["--tennis"]))
        XCTAssertTrue(AppDelegate.usesDesktop(bundleID: nil, arguments: ["--desktop"]))
    }

    func testDisplaySeamsCornersTopRowAndDisconnectedDisplay() {
        let main = DesktopDisplay(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), workArea: .zero, scale: 2)
        let left = DesktopDisplay(frame: CGRect(x: -1920, y: -98, width: 1920, height: 1080), workArea: work, scale: 1)
        let above = DesktopDisplay(frame: CGRect(x: -660, y: 982, width: 1600, height: 900), workArea: .zero, scale: 2)
        let list = [left, main, above]
        XCTAssertEqual(DesktopDisplay.at(CGPoint(x: 0, y: 982), in: list), main)
        XCTAssertEqual(DesktopDisplay.at(CGPoint(x: -0.5, y: 982), in: list), left)
        XCTAssertEqual(DesktopDisplay.at(CGPoint(x: 0, y: 982.5), in: list), above)
        XCTAssertEqual(DesktopDisplay.at(CGPoint(x: -1890, y: -97.75), in: list), left)
        XCTAssertEqual(DesktopDisplay.at(CGPoint(x: 1511.5, y: 0), in: list), main)
        XCTAssertEqual(DesktopDisplay.at(CGPoint(x: -1560, y: -77), in: [main]), main)
        XCTAssertNil(DesktopDisplay.at(.zero, in: []))
    }

    func testTapBetweenSamplesReleaseAndNoDuplicateOnHold() {
        var source = DesktopButtons(count: .max, held: false)
        let quick = source.sample(count: 0, held: false)
        XCTAssertTrue(quick.tap)
        XCTAssertFalse(quick.down)
        XCTAssertFalse(source.sample(count: 0, held: false).tap)
        XCTAssertTrue(source.sample(count: 1, held: true).down)
        XCTAssertFalse(source.sample(count: 1, held: true).tap)
        XCTAssertFalse(source.sample(count: 1, held: false).tap)
        var resumed = DesktopButtons(count: 4, held: true)
        XCTAssertFalse(resumed.sample(count: 4, held: true).down)
        XCTAssertFalse(resumed.sample(count: 4, held: false).tap)
        XCTAssertTrue(resumed.sample(count: 5, held: true).down)
    }

    func testPounceDoesNotTakeBallOrChangeClickAndDragIsDistinct() {
        var dog = DesktopChase(pointer: middle, bounds: work, size: .medium, at: 0)
        dog.observe(middle, leftDown: true, at: 0)
        dog.observe(middle, leftDown: false, at: 0.02)
        XCTAssertEqual(dog.lastPounce, 0.02)
        var maxBow: Float = 0
        var maxPaw: Float = 0
        for step in 1...72 {
            let t = Double(step) / 60
            dog.advance(to: t)
            let f = dog.frame(at: t)
            XCTAssertNil(f.ball)
            XCTAssertNil(f.cursor)
            XCTAssertEqual(dog.pointer, middle)
            XCTAssertTrue(f.desktop)
            maxBow = max(maxBow, f.actor.bow)
            maxPaw = max(maxPaw, f.actor.paws[0].y)
            XCTAssertGreaterThan(dog.opacity, 0.97)
            XCTAssertEqual(dog.frame(at: t, reducedMotion: true).actor.bow, 0)
        }
        XCTAssertGreaterThan(maxBow, 0.97)
        XCTAssertGreaterThan(maxPaw, 0.31)
        dog.observe(middle, leftDown: true, at: 1.2)
        let end = CGPoint(x: -291.5, y: middle.y)
        dog.observe(end, leftDown: true, at: 1.21)
        XCTAssertTrue(dog.dragging)
        XCTAssertEqual(dog.pointer, end)
        XCTAssertGreaterThan(abs(dog.center.x - end.x), 300)
        dog.observe(middle, leftDown: true, at: 1.4)
        XCTAssertTrue(dog.dragging)
        dog.observe(middle, leftDown: false, at: 1.5)
        XCTAssertFalse(dog.dragging)
        XCTAssertEqual(dog.lastPounce, 0.02)
    }

    func testNoDogOcclusionAndNoUnboundedCatchupAfterWake() {
        for size in DesktopSize.allCases {
            var dog = DesktopChase(pointer: middle, bounds: work, size: size, at: 1)
            let previous = dog.center
            dog.observe(previous, leftDown: false, at: 1.01)
            XCTAssertEqual(dog.opacity, 0)
            dog.advance(to: 100_001)
            XCTAssertTrue(work.contains(dog.center))
            XCTAssertEqual(dog.framesPerSecond(at: 100_002, reducedMotion: false, lowPower: false), 0)
            dog.observe(middle, leftDown: false, at: 100_003)
            XCTAssertEqual(dog.framesPerSecond(at: 100_003, reducedMotion: false, lowPower: false), 60)
            XCTAssertEqual(dog.framesPerSecond(at: 100_003, reducedMotion: true, lowPower: false), 30)
            XCTAssertEqual(dog.framesPerSecond(at: 100_003, reducedMotion: false, lowPower: true), 30)
            XCTAssertEqual(dog.framesPerSecond(at: 100_005, reducedMotion: false, lowPower: false), 15)
            for i in 1...69 { dog.advance(to: 100_003 + Double(i) / 15) }
            XCTAssertTrue(dog.frame(at: 100_008).actor.sitting)
            XCTAssertEqual(dog.opacity, 1)
        }
    }

    func testEdgesAndMixedScalePositionsInPoints() {
        var checks = 0
        for size in DesktopSize.allCases {
            for x in [work.minX, work.minX + 0.5, middle.x, work.maxX - 1] {
                for y in [work.minY + 0.5, middle.y, work.maxY - 1, work.maxY] {
                    let cursor = CGPoint(x: x, y: y)
                    var dog = DesktopChase(pointer: cursor, bounds: work, size: size, at: 0)
                    for i in 1...90 {
                        let time = Double(i) / 60
                        if i == 2 || i == 6 { dog.observe(cursor, leftDown: i == 2, at: time) }
                        dog.advance(to: time)
                        XCTAssertEqual(dog.pointer, cursor)
                        XCTAssertGreaterThan(dog.opacity, 0.97)
                        XCTAssertTrue(work.insetBy(dx: size.pointsPerUnit * 2.8, dy: size.pointsPerUnit * 2.1).contains(dog.center))
                        checks += 1
                    }
                }
            }
        }
        XCTAssertEqual(checks, 4320)
    }

    func testFastHorizontalReversalsKeepHotspotExactAndDogOffTheTextLine() {
        for size in DesktopSize.allCases {
            var dog = DesktopChase(pointer: middle, bounds: work, size: size, at: 0)
            for i in 1...240 {
                let time = Double(i) / 60
                let point = CGPoint(x: middle.x + 640 * sin(time * 6), y: middle.y)
                dog.observe(point, leftDown: false, at: time)
                XCTAssertEqual(dog.pointer, point)
                XCTAssertEqual(dog.markerOpacity(at: time), 0.96)
                dog.advance(to: time)
                XCTAssertGreaterThan(abs(dog.center.y - point.y), 2.15 * size.pointsPerUnit + 14)
                XCTAssertEqual(dog.opacity, 1)
            }
        }
    }

    func testDragKeepsTheMarkerTransparentAndDoesNotMoveOrThrowIt() {
        var dog = DesktopChase(pointer: middle, bounds: work, size: .medium, at: 0)
        XCTAssertLessThan(dog.markerOpacity(at: 1.0), dog.markerOpacity(at: 0.5))
        dog.observe(middle, leftDown: true, at: 1.1)
        XCTAssertLessThan(dog.markerOpacity(at: 1.1), 0.7)
        for i in 1...60 {
            let point = CGPoint(x: middle.x + 5 * CGFloat(i), y: middle.y)
            let t = 1.1 + Double(i) / 60
            dog.observe(point, leftDown: true, at: t)
            dog.advance(to: t)
            XCTAssertEqual(dog.pointer, point)
            XCTAssertTrue(dog.dragging)
            XCTAssertLessThan(dog.markerOpacity(at: t), 0.35)
            XCTAssertLessThan(dog.opacity, 0.6)
            XCTAssertNil(dog.frame(at: t).ball)
        }
        dog.observe(dog.pointer, leftDown: false, at: 2.2)
        XCTAssertFalse(dog.dragging)
        XCTAssertEqual(dog.lastPounce, -.infinity)
        XCTAssertGreaterThan(dog.markerOpacity(at: 2.2), 0.95)
    }

    func testNestedSleepMenuAndUserPause() {
        var state = DesktopState()
        XCTAssertTrue(state.follows)
        state.set(.asleep, true)
        state.set(.displayOff, true)
        state.set(.inactiveSession, true)
        state.set(.asleep, false)
        XCTAssertFalse(state.follows)
        state.set(.inactiveSession, false)
        XCTAssertFalse(state.follows)
        state.paused = true
        state.set(.displayOff, false)
        XCTAssertFalse(state.follows)
        state.set(.playing, true)
        state.paused = false
        XCTAssertFalse(state.follows)
        state.set(.menu, true)
        state.set(.playing, false)
        XCTAssertFalse(state.follows)
        state.set(.menu, false)
        XCTAssertTrue(state.follows)
    }

    @MainActor func testMarkerHasClearCoreBrightSeamsAndNoHotspotRounding() async throws {
        _ = NSApplication.shared
        let marker = TennisMarker()
        let panel = DesktopPanel(view: marker)
        defer { panel.close() }
        for scale: CGFloat in [1, 2] {
            let image = try XCTUnwrap(TennisMarker.image(scale: scale))
            let data = try XCTUnwrap(image.dataProvider?.data)
            let bytes = try XCTUnwrap(CFDataGetBytePtr(data))
            var green = 0, white = 0
            for y in 0..<image.height {
                for x in 0..<image.width {
                    let offset = y * image.bytesPerRow + x * 4
                    let r = bytes[offset], g = bytes[offset+1], b = bytes[offset+2], a = bytes[offset+3]
                    let distance = hypot(CGFloat(x) + 0.5 - CGFloat(image.width) / 2,
                                         CGFloat(y) + 0.5 - CGFloat(image.height) / 2) / scale
                    if distance < 3.7 || distance > 11.9 { XCTAssertEqual(a, 0) }
                    if a > 190 && g > 150 && b < 100 { green += 1 }
                    if a > 185 && min(r, g, b) > 172 { white += 1 }
                }
            }
            XCTAssertGreaterThan(green, 50)
            XCTAssertGreaterThan(white, 12)
            for p in [CGPoint(x: -1980.25, y: -140.375), CGPoint(x: 0.5, y: 0), middle,
                      CGPoint(x: 19.125, y: 1080.5), CGPoint(x: 3200.25, y: 120)] {
                marker.place(at: p, in: panel, backingScale: scale, opacity: 1)
                XCTAssertEqual(marker.hotSpot, p)
            }
        }
        XCTAssertNil(marker.hitTest(.zero))
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.collectionBehavior.contains([.canJoinAllSpaces, .canJoinAllApplications,
                                                          .fullScreenAuxiliary, .ignoresCycle]))
    }

    @MainActor func testMenuActionsRestoreUserChoiceWithoutOpeningAGame() async throws {
        _ = NSApplication.shared
        let id = "local.dogcursor.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        let artist = try Artist(model: .tennis)
        let controls = DesktopController(artist: artist, defaults: defaults)
        var games = 0
        controls.openGame = { games += 1 }
        controls.closeGame = { [weak controls] in controls?.gameClosed() }
        func select(_ title: String) throws {
            let index = controls.menu.indexOfItem(withTitle: title)
            XCTAssertGreaterThanOrEqual(index, 0)
            guard index >= 0 else { return }
            controls.menu.performActionForItem(at: index)
        }
        XCTAssertEqual(controls.size, .medium)
        XCTAssertTrue(controls.menu.items.allSatisfy { $0.keyEquivalent.isEmpty })
        let choices = try XCTUnwrap(controls.menu.item(withTitle: "豆豆大小")?.submenu)
        choices.performActionForItem(at: 2)
        XCTAssertEqual(controls.size, .large)
        XCTAssertEqual(DesktopController(artist: artist, defaults: defaults).size, .large)
        try select("暂停桌面跟随")
        XCTAssertTrue(controls.state.paused)
        try select("打开玩耍窗口")
        XCTAssertEqual(games, 1)
        XCTAssertTrue(controls.state.playing)
        XCTAssertFalse(controls.state.follows)
        try select("关闭玩耍窗口")
        XCTAssertFalse(controls.state.playing)
        XCTAssertTrue(controls.state.paused)
        try select("恢复桌面跟随")
        XCTAssertTrue(controls.state.follows)
        controls.menuWillOpen(controls.menu)
        XCTAssertFalse(controls.state.follows)
        controls.menuDidClose(controls.menu)
        XCTAssertTrue(controls.state.follows)
        XCTAssertTrue(controls.menu.items.contains { $0.title == "退出 Doudou Cursor" })
        controls.shutdown()
    }

    @MainActor func testCompactDesktopCoatMatchesEveryRenderedPixel() async throws {
        let full = try Artist(model: .tennis)
        let slim = try Artist(model: .tennis, desktopOnly: true)
        XCTAssertEqual(full.hairCount / 20, slim.hairCount)
        XCTAssertEqual(full.indexCount, slim.indexCount)
        for size in DesktopSize.allCases {
            var dog = DesktopChase(pointer: middle, bounds: work, size: size, at: 0)
            for i in 0...36 {
                let time = Double(i) / 30
                if i == 2 { dog.observe(middle, leftDown: true, at: time) }
                if i == 5 { dog.observe(middle, leftDown: false, at: time) }
                dog.advance(to: time)
                guard i % 9 == 0 else { continue }
                let n = Int(size.canvasSide) * (i % 2 + 1)
                let frame = dog.frame(at: time)
                let expected = try full.render(frame, width: n, height: n, quality: 0)
                let actual = try slim.render(frame, width: n, height: n, quality: 0)
                XCTAssertEqual(actual, expected)
            }
        }
    }

    @MainActor func testDesktopMetalTransparencyAndCollarAtAllSizes() async throws {
        let artist = try Artist(model: .tennis, desktopOnly: true)
        for size in DesktopSize.allCases {
            for scale in [1, 2] {
                let side = Int(size.canvasSide) * scale
                var dog = DesktopChase(pointer: middle, bounds: work, size: size, at: 0)
                for i in 0...48 {
                    let time = Double(i) / 12
                    if i == 1 { dog.observe(middle, leftDown: true, at: time) }
                    if i == 2 { dog.observe(middle, leftDown: false, at: time) }
                    dog.advance(to: time)
                    guard [0, 4, 6, 12, 48].contains(i) else { continue }
                    let pixels = try artist.render(dog.frame(at: time), width: side, height: side, quality: 0)
                    var clear = 0, red = 0, solid = 0, edge = 0
                    pixels.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
                        for j in 0..<(side * side) {
                            let b = Int(p[4*j]), g = Int(p[4*j+1]), r = Int(p[4*j+2]), a = Int(p[4*j+3])
                            if a == 0 { clear += 1 }
                            if a == 255 { solid += 1 }
                            if r > 83 && r > g * 2 && r > b * 2 { red += 1 }
                            if (j < side || j % side == 0 || j % side == side - 1 || j >= side * (side - 1)), a > 20 {
                                edge += 1
                            }
                        }
                    }
                    XCTAssertGreaterThan(clear, side * side / 2)
                    XCTAssertGreaterThan(solid, 180)
                    XCTAssertGreaterThan(red, 0)
                    XCTAssertEqual(edge, 0)
                }
            }
        }
    }
}
