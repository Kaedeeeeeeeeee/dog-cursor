import XCTest
import simd
@testable import RedCollarKit

final class DesktopPursuitTests: XCTestCase {
    private let area = CGRect(x: -840, y: -600, width: 1680, height: 1200)
    private let home = CGPoint(x: 0.25, y: 0.75)

    private func dog(_ size: DesktopSize = .medium) -> DesktopChase {
        DesktopChase(pointer: home, bounds: area, size: size, at: 0)
    }

    private func replay(_ chase: inout DesktopChase, _ steps: ClosedRange<Int>, reduced: Bool = false) {
        for i in steps { chase.advance(to: Double(i) / 120, reducedMotion: reduced) }
    }

    func testEyesThenHeadThenTurnThenTakeoffOnAWarpFromRest() {
        var d = dog()
        replay(&d, 1...480)
        let p = d.center
        let before = d.frame(at: 4).actor
        XCTAssertEqual(d.phase, .resting)
        let jump = CGPoint(x: -750, y: -40)
        d.observe(jump, leftDown: false, at: 4)
        XCTAssertEqual(d.pointer, jump)
        XCTAssertNil(d.stationaryDuration(at: 4))
        replay(&d, 481...483)
        let eyes = d.frame(at: 4.025).actor
        XCTAssertGreaterThan(length(eyes.glance - before.glance), 0.30)
        XCTAssertLessThan(abs(eyes.yaw - before.yaw), 0.07)
        replay(&d, 484...495)
        let head = d.frame(at: 4.125).actor
        XCTAssertGreaterThan(abs(head.yaw - before.yaw), 0.32)
        XCTAssertEqual(head.heading, before.heading, accuracy: 0.001)
        XCTAssertEqual(d.center, p)
        XCTAssertEqual(d.phase, .noticing)
        replay(&d, 496...515)
        XCTAssertEqual(d.phase, .turning)
        XCTAssertGreaterThan(abs(shortest(d.frame(at: 4.29).actor.heading - before.heading)), 0.15)
        XCTAssertEqual(d.center, p)
        replay(&d, 516...600)
        XCTAssertLessThan(d.center.x, p.x - 60)
        XCTAssertGreaterThan(length(d.velocity), 125)
    }

    func testBurstOfNewFarSamplesCannotRestartTheReaction() {
        for rate in [30, 60, 120, 240] {
            var d = dog()
            let start = d.center
            var seenPursuit = false
            var last = false
            var reactions = 0
            for i in 1...rate * 2 {
                let t = Double(i) / Double(rate)
                let p = CGPoint(x: i.isMultiple(of: 2) ? 775 : 526, y: 134 + sin(t) * 15)
                d.observe(p, leftDown: false, at: t)
                XCTAssertEqual(d.pointer, p)
                d.advance(to: t)
                if d.phase == .noticing && !last { reactions += 1 }
                last = d.phase == .noticing
                if t < 0.7 && d.velocity.x > 105 { seenPursuit = true }
            }
            XCTAssertEqual(reactions, 1)
            XCTAssertTrue(seenPursuit)
            XCTAssertGreaterThan(d.center.x - start.x, 320)
        }
    }

    func testSmallMovementsAreWatchedWithoutDraggingTheBodyAround() {
        var d = dog()
        let start = d.center
        let before = d.frame(at: 0).actor.glance
        for i in 1...360 {
            let t = Double(i) / 120
            let p = CGPoint(x: home.x + 7 * sin(4 * t), y: home.y + 4 * cos(3 * t))
            d.observe(p, leftDown: false, at: t)
            d.advance(to: t)
            XCTAssertEqual(d.center, start)
            XCTAssertEqual(d.velocity, .zero)
            XCTAssertEqual(d.opacity, 1)
        }
        XCTAssertGreaterThan(length(d.frame(at: 3).actor.glance - before), 0.15)
    }

    func testStopsOnTheApproachSideFromEightBearingsAndCanJumpVertically() {
        for i in 0..<8 {
            var d = dog()
            let direction = forward2(Float(i) * .pi / 4)
            let p = CGPoint(x: d.center.x + CGFloat(direction.x) * 454,
                            y: d.center.y + CGFloat(direction.y) * 454)
            d.observe(p, leftDown: false, at: 0)
            var airborne = false
            var last = d.center
            var maxLift: Float = 0
            for step in 1...480 {
                let t = Double(step) / 120
                d.advance(to: t)
                XCTAssertLessThanOrEqual(length(screenDelta(last, d.center)), 920 / 120 + 0.01)
                last = d.center
                if d.phase == .leaping {
                    airborne = true
                    maxLift = max(maxLift, d.frame(at: t).actor.paws.map(\.y).min()!)
                }
                XCTAssertEqual(d.opacity, 1)
                XCTAssertEqual(d.pointer, p)
            }
            let residual = screenDelta(d.center, p)
            XCTAssertLessThan(length(residual), 128)
            XCTAssertGreaterThan(dot(residual, direction), 36)
            XCTAssertLessThan(abs(dot(residual, SIMD2<Float>(-direction.y, direction.x))), 18)
            XCTAssertEqual(d.velocity, .zero)
            XCTAssertNotNil(d.stationaryDuration(at: 4))
            if i == 2 || i == 6 {
                XCTAssertTrue(airborne)
                XCTAssertGreaterThan(maxLift, 0.44)
            }
        }
    }

    func testReversalInFlightKeepsMomentumBeforeLandingAndTurningBack() throws {
        var d = dog()
        d.observe(CGPoint(x: 745, y: 150), leftDown: false, at: 0)
        let launch = try XCTUnwrap((1...240).first { i in
            d.advance(to: Double(i) / 120)
            return d.phase == .leaping
        })
        let before = d.center
        let oldVelocity = d.velocity
        let back = CGPoint(x: -634, y: -260)
        d.observe(back, leftDown: false, at: Double(launch) / 120)
        replay(&d, (launch+1)...(launch+15))
        XCTAssertEqual(d.phase, .leaping)
        XCTAssertGreaterThan(d.center.x, before.x + 12)
        XCTAssertEqual(d.velocity, oldVelocity)
        XCTAssertEqual(d.pointer, back)
        var recovery = false
        var returned = false
        for i in (launch+16)...(launch+480) {
            d.advance(to: Double(i) / 120)
            if d.phase == .recovering { recovery = true }
            if d.velocity.x < -120 { returned = true }
        }
        XCTAssertTrue(recovery && returned)
        XCTAssertLessThan(length(screenDelta(d.center, back)), 125)
        XCTAssertEqual(d.lastPounce, -.infinity)
    }

    func testNewDisplayKeepsLocationReactionAndDragInsteadOfRespawning() {
        let left = CGRect(x: -1500, y: -80, width: 1500, height: 900)
        let right = CGRect(x: 0, y: 0, width: 1512, height: 956)
        var d = DesktopChase(pointer: CGPoint(x: -910, y: 240), bounds: left, size: .medium, at: 0)
        let start = d.center
        d.setWorkArea(right, occupied: left)
        let p = CGPoint(x: 900.125, y: 640.25)
        d.observe(p, leftDown: false, at: 0)
        replay(&d, 1...12)
        XCTAssertEqual(d.center, start)
        XCTAssertEqual(d.pointer, p)
        XCTAssertEqual(d.phase, .noticing)
        var last = d.center
        for i in 13...720 {
            d.advance(to: Double(i) / 120)
            XCTAssertLessThan(length(screenDelta(last, d.center)), 8)
            last = d.center
        }
        XCTAssertTrue(right.contains(d.center))
        XCTAssertLessThan(length(screenDelta(d.center, p)), 126)
        d.observe(p, leftDown: true, at: 6)
        d.observe(CGPoint(x: 12, y: 430), leftDown: true, at: 6.05)
        d.setWorkArea(left, occupied: right)
        d.observe(CGPoint(x: -50, y: 430), leftDown: true, at: 6.1)
        XCTAssertTrue(d.dragging)
        XCTAssertLessThanOrEqual(d.opacity, 0.58)
        d.observe(d.pointer, leftDown: false, at: 6.2)
        XCTAssertEqual(d.lastPounce, -.infinity)
    }

    func testImmediateDisplayReversalWhileInTheSeamKeepsMomentum() {
        let left = CGRect(x: -1440, y: -84, width: 1440, height: 980)
        let right = CGRect(x: 0, y: 0, width: 1680, height: 1100)
        for size in DesktopSize.allCases {
            let home = CGPoint(x: -830.5, y: 510.25)
            var d = DesktopChase(pointer: home, bounds: left, size: size, at: 0)
            d.setWorkArea(right, occupied: left)
            d.observe(CGPoint(x: 1320, y: 480), leftDown: false, at: 0)
            var turned = false
            for i in 1...1080 {
                let t = Double(i)/120
                let old = d.center
                if !turned && (-27 ..< 0).contains(old.x) {
                    let velocity = d.velocity
                    d.setWorkArea(left, occupied: left)
                    XCTAssertEqual(d.center, old)
                    XCTAssertEqual(d.velocity, velocity)
                    d.observe(home, leftDown: false, at: t)
                    turned = true
                }
                d.advance(to: t)
                XCTAssertLessThan(length(screenDelta(old, d.center)), 7.68, "\(size) tick \(i)")
            }
            XCTAssertTrue(turned)
            XCTAssertLessThan(length(screenDelta(d.center, home)), 132)
            XCTAssertEqual(d.phase, .resting)
        }
    }

    func testStationaryClockRequiresASettledDogAndResetsOnInteraction() throws {
        var d = dog()
        replay(&d, 1...120)
        XCTAssertEqual(try XCTUnwrap(d.stationaryDuration(at: 1)), 1, accuracy: 0.01)
        d.observe(home, leftDown: true, at: 1)
        XCTAssertNil(d.stationaryDuration(at: 1))
        d.observe(home, leftDown: false, at: 1.01)
        replay(&d, 121...175)
        XCTAssertNil(d.stationaryDuration(at: 1.46))
        replay(&d, 176...240)
        XCTAssertTrue((0.25...0.34).contains(try XCTUnwrap(d.stationaryDuration(at: 2))))
        d.observe(CGPoint(x: 800, y: 512), leftDown: false, at: 2)
        XCTAssertNil(d.stationaryDuration(at: 2))
        replay(&d, 241...382)
        XCTAssertNil(d.stationaryDuration(at: 3.2))
    }

    func testQuietBallOnAnUltrawideDisplayDoesNotFreezeARunningDog() throws {
        let wide = CGRect(x: -3270, y: -10, width: 5120, height: 1120)
        let goal = CGPoint(x: wide.maxX - 3, y: wide.maxY - 1)
        var d = DesktopChase(pointer: CGPoint(x: wide.minX + 3, y: 8), bounds: wide, size: .small, at: 0)
        d.observe(goal, leftDown: false, at: 0)
        var t = 0.0
        var sawLongRun = false
        while t < 15 {
            let fps = d.framesPerSecond(at: t, reducedMotion: false, lowPower: true)
            if fps == 0 { break }
            XCTAssertLessThanOrEqual(fps, 30)
            t += 1 / Double(fps)
            d.advance(to: t)
            if t > 4.5 && length(d.velocity) > 30 { sawLongRun = true }
        }
        XCTAssertTrue(sawLongRun)
        XCTAssertLessThan(t, 15)
        XCTAssertEqual(d.velocity, .zero)
        XCTAssertLessThan(length(screenDelta(d.center, goal)), 110)
        XCTAssertEqual(d.phase, .resting)
        XCTAssertGreaterThan(try XCTUnwrap(d.stationaryDuration(at: t)), 3)
    }

    func testAContestedHotspotFadesAtOnceAndClearsOnAllFourEdges() {
        for size in DesktopSize.allCases {
            for x in [area.minX, area.midX, area.maxX] {
                for y in [area.minY, area.midY, area.maxY] {
                    var d = DesktopChase(pointer: CGPoint(x: x, y: y), bounds: area, size: size, at: 0)
                    let p = d.center
                    d.observe(p, leftDown: false, at: 0.01)
                    XCTAssertEqual(d.opacity, 0)
                    replay(&d, 1...320)
                    XCTAssertEqual(d.pointer, p)
                    XCTAssertEqual(d.opacity, 1)
                    XCTAssertEqual(d.velocity, .zero)
                    XCTAssertTrue(area.insetBy(dx: size.pointsPerUnit * 2.8, dy: size.pointsPerUnit * 2.1).contains(d.center))
                    XCTAssertNotNil(d.stationaryDuration(at: 2.7))
                }
            }
        }
    }

    func testOccasionalStopUnderSteadyMotionIsBriefAndResumesUnprompted() {
        var d = dog()
        replay(&d, 1...295)
        var watched = false
        var chasedAgain = false
        for i in 296...720 {
            let t = Double(i) / 120
            let p = CGPoint(x: home.x + (t - 2.46) * 105, y: home.y)
            d.observe(p, leftDown: false, at: t)
            d.advance(to: t)
            if d.phase == .watching && length(d.velocity) < 1 && length(screenDelta(d.center, p)) > 120 {
                watched = true
            }
            if watched && d.velocity.x > 45 { chasedAgain = true }
        }
        XCTAssertTrue(watched && chasedAgain)
    }

    func testReducedMotionDoesNotSnapOrLeap() {
        var d = dog()
        let p = CGPoint(x: -664, y: -441)
        d.observe(p, leftDown: false, at: 0)
        for i in 1...720 {
            let last = d.center
            d.advance(to: Double(i) / 120, reducedMotion: true)
            XCTAssertLessThanOrEqual(length(screenDelta(last, d.center)), 250 / 120 + 0.01)
            XCTAssertNotEqual(d.phase, .leaping)
            XCTAssertNotEqual(d.phase, .noticing)
        }
        XCTAssertLessThan(length(screenDelta(d.center, p)), 123)
        XCTAssertEqual(d.velocity, .zero)
    }
}
