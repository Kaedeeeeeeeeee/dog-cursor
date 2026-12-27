import AppKit
import XCTest
@testable import RedCollar
@testable import RedCollarKit

final class DesktopBallPlayTests: XCTestCase {
    private let rect = CGRect(x: -1440, y: -830, width: 1440, height: 900)
    private let p = CGPoint(x: -430.875, y: -320.625)

    func testSingleVisitMouthLockReturnAndSleep() throws {
        for size in DesktopSize.allCases {
            for point in [p, CGPoint(x: rect.minX + 80.25, y: p.y)] {
                var dog = DesktopChase(pointer: point, bounds: rect, size: size, at: 0)
                var play = DesktopBallPlay(seed: 7)
                var phases = [DesktopBallPlay.Phase]()
                var previous = point, maxLift: CGFloat = 0
                var travel: CGFloat = 0
                var lastToy = false, starts = 0
                for i in 0...900 {
                    let t = Double(i) / 60
                    dog.advance(to: t)
                    let base = dog.frame(at: t)
                    let visit = play.sample(at: t, pointer: point, home: dog.center, bounds: rect,
                                            size: size, base: base, allowed: true)
                    XCTAssertEqual(dog.pointer, point)
                    XCTAssertNil(visit?.frame.ball)
                    XCTAssertNil(visit?.frame.cursor)
                    if let v = visit {
                        if phases.last != v.phase { phases.append(v.phase) }
                        if t < 1.65 {
                            XCTAssertEqual(v.center, dog.center)
                            XCTAssertNil(v.toy)
                            XCTAssertEqual(v.phase, .watching)
                        }
                        if v.phase == .sniffing {
                            travel = max(travel, hypot(v.center.x - dog.center.x, v.center.y - dog.center.y))
                            XCTAssertNil(v.toy)
                        }
                        if let toy = v.toy {
                            if !lastToy { starts += 1 }
                            if toy.grip == 1 {
                                let m = v.frame.actor.mouthPosition(at: .zero)
                                let k = size.pointsPerUnit
                                XCTAssertEqual(toy.center.x, v.center.x + k * CGFloat(m.x), accuracy: 0.0001)
                                let dy = cos(v.frame.elevation) * (m.y - v.frame.focus.y) - sin(v.frame.elevation) * m.z
                                XCTAssertEqual(toy.center.y, v.center.y + k * CGFloat(dy), accuracy: 0.0001)
                                XCTAssertLessThan(toy.radius, k * 0.35)
                                XCTAssertEqual(v.frame.actor.jaw, 1)
                            } else {
                                XCTAssertEqual(toy.center, point)
                            }
                            maxLift = max(maxLift, toy.center.y - point.y)
                            XCTAssertLessThan(max(abs(toy.center.x - point.x), abs(toy.center.y - point.y)) + 13, 63)
                        }
                    }
                    let current = visit?.toy?.center ?? point
                    XCTAssertLessThan(hypot(current.x - previous.x, current.y - previous.y), size.pointsPerUnit * 0.16)
                    previous = current
                    lastToy = visit?.toy != nil
                }
                XCTAssertEqual(starts, 1)
                XCTAssertEqual(phases, [.watching,.approaching,.sniffing,.pickingUp,.playing,.puttingDown,.backingAway])
                XCTAssertGreaterThan(maxLift, size.pointsPerUnit)
                XCTAssertGreaterThan(travel, size.pointsPerUnit * 2)
                XCTAssertFalse(play.active)
                XCTAssertEqual(previous, point)
                XCTAssertTrue(dog.frame(at: 15).actor.sitting)
            }
        }
    }

    func testNoBorrowDuringVetoNearEdgesOrAfterSuspension() {
        for point in [p, CGPoint(x: -2, y: -822), CGPoint(x: -130, y: 69)] {
            var dog = DesktopChase(pointer: point, bounds: rect, size: .medium, at: 0)
            var play = DesktopBallPlay(seed: 10)
            for i in 0...180 {
                let t = Double(i) / 15
                dog.advance(to: t)
                let v = play.sample(at: t, pointer: point, home: dog.center, bounds: rect,
                                    size: .medium, base: dog.frame(at: t), allowed: point != p)
                XCTAssertNil(v?.toy)
                XCTAssertFalse(play.active)
            }
        }
        var play = DesktopBallPlay(seed: 12)
        let dog = DesktopChase(pointer: p, bounds: rect, size: .medium, at: 0)
        for i in 0...65 {
            let t = Double(i) / 30
            _ = play.sample(at: t, pointer: p, home: dog.center, bounds: rect, size: .medium,
                            base: dog.frame(at: t), allowed: true)
        }
        XCTAssertTrue(play.active)
        XCTAssertNil(play.sample(at: 42, pointer: p, home: dog.center, bounds: rect, size: .medium,
                                 base: dog.frame(at: 42), allowed: true))
        XCTAssertFalse(play.active)
    }

    func testLongPauseDoesNotLoopAndSubsequentVisitsVary() {
        let dog = DesktopChase(pointer: p, bounds: rect, size: .medium, at: 0)
        var play = DesktopBallPlay(seed: 380)
        let standing = dog.frame(at: 0)
        var outcomes = Set<String>()
        for episode in 0..<18 {
            let start = Double(episode) * 90
            play.interrupt(at: start)
            var entered = false, carried = false, pickups = 0
            for tick in 0...750 {
                let t = start + Double(tick) / 10
                let v = play.sample(at: t, pointer: p, home: dog.center, bounds: rect, size: .medium,
                                    base: standing, allowed: true)
                if v?.phase == .sniffing { entered = true }
                if v?.toy != nil && !carried { pickups += 1 }
                carried = v?.toy != nil
            }
            XCTAssertLessThanOrEqual(pickups, 1)
            outcomes.insert(pickups > 0 ? "play" : entered ? "sniff" : "skip")
        }
        XCTAssertEqual(outcomes, ["skip", "sniff", "play"])
    }

    func testInterruptBeforeNextDrawIncludingBriefAndAuxiliaryClicks() throws {
        let initial = DesktopInput(point: p, held: false, leftPressCount: 1)
        var scene = DesktopScene(input: initial, bounds: rect, size: .medium, at: 0, seed: 7)
        var time = 0.0
        for i in 0...300 {
            time = Double(i) / 30
            scene.observe(initial, at: time)
            _ = scene.advance(to: time)
            if scene.visit?.phase == .playing { break }
        }
        XCTAssertTrue(scene.playing)
        XCTAssertNotNil(scene.toy)
        let moved = CGPoint(x: p.x + 0.01, y: p.y)
        let samples = [
            DesktopInput(point: moved, held: false, leftPressCount: 1),
            DesktopInput(point: p, held: true, leftPressCount: 2),
            DesktopInput(point: moved, held: true, leftPressCount: 2),
            DesktopInput(point: p, held: false, leftPressCount: 2),
            DesktopInput(point: p, held: false, leftPressCount: 1, otherHeld: true),
            DesktopInput(point: p, held: false, leftPressCount: 1, otherPressCount: 1),
            DesktopInput(point: p, held: false, leftPressCount: 1, movementCount: 2),
            initial
        ]
        for input in samples {
            var copy = scene
            let onScreen = copy.center
            XCTAssertTrue(copy.observe(input, at: time + 0.001, notified: input == initial))
            XCTAssertFalse(copy.playing)
            XCTAssertNil(copy.toy)
            XCTAssertEqual(copy.chase.pointer, input.point)
            XCTAssertEqual(copy.center, onScreen)
            XCTAssertEqual(copy.chase.center, onScreen, "No easing back to the old home")
            XCTAssertEqual(copy.chase.opacity, 0)
            XCTAssertGreaterThan(copy.cadence(at: time + 0.001), 0)
            let pose = copy.advance(to: time + 0.02)
            XCTAssertNil(copy.toy)
            XCTAssertNil(pose.ball)
            XCTAssertEqual(pose.actor.jaw, 0)
            for j in 1...180 {
                let now = time + Double(j) / 15
                copy.observe(initial, at: now)
                _ = copy.advance(to: now)
                XCTAssertFalse(copy.playing, "Cooldown must survive interruption")
            }
            XCTAssertEqual(copy.chase.opacity, 1)
            XCTAssertEqual(copy.cadence(at: time + 12), 0)
        }
    }

    func testHostCadenceKeepsPlayingBeyondIdleCutoffThenStops() {
        let input = DesktopInput(point: p, held: false, leftPressCount: 0)
        var scene = DesktopScene(input: input, bounds: rect, size: .medium, at: 0, seed: 7)
        var t = 0.0
        var liftedAfterCutoff = false
        while t < 16 {
            scene.observe(input, at: t)
            let baseline = scene.chase.framesPerSecond(at: t, reducedMotion: false, lowPower: false)
            let hz = scene.cadence(at: t)
            guard hz > 0 else { break }
            _ = scene.advance(to: t)
            if let toy = scene.toy, toy.center.y > p.y + 10, baseline == 0 {
                XCTAssertGreaterThanOrEqual(hz, 30)
                liftedAfterCutoff = true
                var disabled = scene
                XCTAssertTrue(disabled.observe(input, at: t, enabled: false))
                XCTAssertNil(disabled.toy)
                XCTAssertFalse(disabled.playing)
                var stopped = scene
                stopped.changeDisplay(to: rect, occupied: rect, at: t)
                XCTAssertFalse(stopped.playing)
                XCTAssertNil(stopped.toy)
            }
            t += 1 / Double(hz)
        }
        XCTAssertTrue(liftedAfterCutoff)
        XCTAssertLessThan(t, 14)
        XCTAssertFalse(scene.playing)
    }

    func testMoveDuringEveryPhaseImmediatelyInvalidatesTheVisit() {
        var play = DesktopBallPlay(seed: 32)
        var seen = Set<String>()
        var dog = DesktopChase(pointer: p, bounds: rect, size: .small, at: 0)
        for tick in 0...420 {
            let t = Double(tick) / 30
            dog.advance(to: t)
            let base = dog.frame(at: t)
            guard let v = play.sample(at: t, pointer: p, home: dog.center, bounds: rect,
                                      size: dog.size, base: base, allowed: true) else { continue }
            seen.insert(v.phase.rawValue)
            var moved = play
            let pointer = CGPoint(x: p.x.nextUp, y: p.y)
            XCTAssertNil(moved.sample(at: t, pointer: pointer, home: dog.center, bounds: rect,
                                      size: dog.size, base: base, allowed: true))
            XCTAssertFalse(moved.active)
        }
        XCTAssertEqual(seen.count, 7)
    }

    @MainActor func testSingleLayerAndNeutralSightAtFractionalHotspot() async throws {
        _ = NSApplication.shared
        let dog = DesktopChase(pointer: p, bounds: rect, size: .medium, at: 0)
        var play = DesktopBallPlay(seed: 7)
        var token: DesktopBallPlay.Toy?
        for i in 0...270 {
            let t = Double(i) / 30
            let v = play.sample(at: t, pointer: p, home: dog.center, bounds: rect, size: .medium,
                                base: dog.frame(at: t), allowed: true)
            if v?.phase == .playing { token = v?.toy; break }
        }
        let toy = try XCTUnwrap(token)
        let marker = TennisMarker()
        let panel = DesktopPanel(view: marker)
        defer { panel.close() }
        for scale: CGFloat in [1,2] {
            let sight = try XCTUnwrap(TennisMarker.image(scale: scale, sightOnly: true))
            let pixels = try XCTUnwrap(sight.dataProvider?.data)
            let bytes = try XCTUnwrap(CFDataGetBytePtr(pixels))
            var ink = 0
            for y in 0..<sight.height {
                for x in 0..<sight.width {
                    let j = y * sight.bytesPerRow + x * 4
                    if bytes[j+3] > 45 { ink += 1 }
                    XCTAssertEqual(bytes[j+1], bytes[j])
                }
            }
            XCTAssertGreaterThan(ink, 10)
            marker.place(at: p, in: panel, backingScale: scale, opacity: 0.55, toy: toy)
            XCTAssertTrue(marker.showingToy)
            XCTAssertEqual(marker.hotSpot, p)
            XCTAssertEqual(marker.visualCenter.x, toy.center.x, accuracy: 0.0001)
            XCTAssertEqual(marker.visualCenter.y, toy.center.y, accuracy: 0.0001)
            XCTAssertEqual(marker.layer?.sublayers?.count, 2)
            XCTAssertFalse(panel.isVisible)
            let q = CGPoint(x: p.x + 0.125, y: p.y + 0.25)
            marker.place(at: q, in: panel, backingScale: scale, opacity: 0.96)
            XCTAssertFalse(marker.showingToy)
            XCTAssertEqual(marker.hotSpot, q)
            XCTAssertEqual(marker.visualCenter, q)
            XCTAssertEqual(panel.frame.width, TennisMarker.side)
            XCTAssertEqual(marker.layer?.sublayers?.last?.opacity, 0)
        }
    }
}
