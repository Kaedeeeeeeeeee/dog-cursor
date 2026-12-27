import XCTest
import simd
import WheatKit
@testable import RedCollarKit
@testable import RedCollar

/// Exercise the *production* input, cadence and presentation path without
/// ordering a window, installing a monitor or posting a mouse event.
final class DesktopSceneTests: XCTestCase {
    private let desk = CGRect(x: -1400, y: -970, width: 2540, height: 1860)
    private let start = CGPoint(x: -117.25, y: -45.125)

    private func input(_ p: CGPoint, _ down: Bool = false, _ count: UInt32 = 0) -> DesktopInput {
        DesktopInput(point: p, held: down, leftPressCount: count)
    }

    private func scene(_ size: DesktopSize = .medium) -> DesktopScene {
        DesktopScene(input: input(start), bounds: desk, size: size, at: 0, seed: 7)
    }

    private func carrying(_ size: DesktopSize = .medium) throws -> (DesktopScene, Double) {
        var s = scene(size)
        for i in 0...360 {
            let t = Double(i) / 30
            s.observe(input(start), at: t)
            _ = s.advance(to: t)
            if s.visit?.phase == .playing { return (s,t) }
        }
        XCTFail("Never picked up the first stationary ball")
        throw CocoaError(.coderInvalidValue)
    }

    func testApproachPlayAndHandBackOnlyAfterArrivingFromEverySide() throws {
        for size in DesktopSize.allCases {
            for i in 0..<8 {
                var s = scene(size)
                let v = forward2(Float(i) * .pi / 4)
                let p = CGPoint(x: s.center.x + CGFloat(v.x) * 689, y: s.center.y + CGFloat(v.y) * 689)
                let sample = input(p)
                s.observe(sample, at: 0)
                var t = 0.0, lift: CGFloat = 0
                var visits = 0, carries = 0
                var last = s.center
                var phases = Set<String>()
                while t < 20 {
                    s.observe(sample, at: t)
                    let fps = s.cadence(at: t)
                    if fps == 0 { break }
                    let active = s.playing
                    let ball = s.toy
                    let pose = s.advance(to: t)
                    XCTAssertEqual(s.chase.pointer, p)
                    XCTAssertNil(pose.ball)
                    XCTAssertNil(pose.cursor)
                    if s.playing {
                        let idle = try XCTUnwrap(s.chase.stationaryDuration(at: t))
                        XCTAssertGreaterThanOrEqual(idle, 1.65 - 0.00001)
                        XCTAssertLessThan(length(s.chase.velocity), 2)
                        if !active { visits += 1 }
                        phases.insert(try XCTUnwrap(s.visit).phase.rawValue)
                        XCTAssertLessThan(length(screenDelta(last, s.center)), 6)
                    }
                    if let toy = s.toy {
                        if ball == nil { carries += 1 }
                        lift = max(lift, toy.center.y - p.y)
                        if toy.grip == 1 {
                            let m = pose.actor.mouthPosition(at: .zero)
                            let k = size.pointsPerUnit
                            let left = CGPoint(x: floor(s.center.x), y: floor(s.center.y))
                            let f = s.aligned(pose, panelCenter: left)
                            let x = left.x + CGFloat(f.anchor.x - 0.5) * size.canvasSide + k * CGFloat(m.x)
                            let y = left.y - CGFloat(f.anchor.y - 0.5) * size.canvasSide +
                                CGFloat((m.y - f.focus.y)*cos(f.elevation) - m.z*sin(f.elevation))*k
                            XCTAssertEqual(x, toy.center.x, accuracy: 0.0001)
                            XCTAssertEqual(y, toy.center.y, accuracy: 0.0001)
                        } else { XCTAssertEqual(toy.center, p) }
                    }
                    last = s.center
                    t += 1 / Double(fps)
                }
                let label = "\(size) bearing \(i) phases \(phases)"
                XCTAssertEqual(visits, 1, label)
                XCTAssertEqual(carries, 1, label)
                XCTAssertEqual(phases.count, 7, label)
                XCTAssertGreaterThan(lift, size.pointsPerUnit, label)
                XCTAssertLessThan(t, 20, label)
                XCTAssertEqual(s.chase.phase, .resting)
                XCTAssertNil(s.toy)
                XCTAssertFalse(s.playing)
                XCTAssertEqual(s.center, s.chase.center)
            }
        }
    }

    func testWarpDuringBiteReturnsOneBallBeforeDrawWithoutRewindingTheDog() throws {
        for size in DesktopSize.allCases {
            var (s, t) = try carrying(size)
            let visible = s.center, seat = s.chase.center
            XCTAssertGreaterThan(length(screenDelta(visible, seat)), 20)
            let next = CGPoint(x: 703.125, y: -645.5)
            let sample = input(next)
            t += 0.001
            s.observe(sample, at: t, notified: true)
            XCTAssertNil(s.toy)
            XCTAssertNil(s.visit)
            XCTAssertEqual(s.chase.pointer, next)
            XCTAssertEqual(s.center, visible)
            XCTAssertEqual(s.chase.phase, .noticing)
            XCTAssertEqual(s.chase.markerOpacity(at: t), 0.96)
            XCTAssertEqual(s.chase.opacity, 1)
            XCTAssertEqual(s.cadence(at: t), 60)
            for i in 0...630 {
                let time = t + Double(i) / 60
                s.observe(sample, at: time)
                let pose = s.advance(to: time)
                if i < 8 { XCTAssertEqual(s.center, visible) }
                XCTAssertNil(s.toy)
                XCTAssertNil(pose.ball)
                XCTAssertEqual(pose.actor.jaw, 0)
                XCTAssertFalse(s.playing, "Interruption must not restart the cooldown")
            }
            XCTAssertLessThan(length(screenDelta(s.center, next)), 135)
            XCTAssertEqual(s.chase.phase, .resting)
        }
    }

    func testDragAndAuxiliaryInputsNeverStartOrKeepAToy() throws {
        var (s, t) = try carrying()
        s.observe(input(start, true, 1), at: t + 0.001)
        XCTAssertNil(s.toy)
        t += 0.01
        for i in 1...360 {
            let p = CGPoint(x: start.x + 280 * sin(Double(i) / 15), y: start.y)
            let time = t + Double(i) / 60
            s.observe(input(p, true, 1), at: time)
            _ = s.advance(to: time)
            XCTAssertEqual(s.chase.pointer, p)
            XCTAssertTrue(s.chase.dragging)
            XCTAssertNil(s.toy)
            XCTAssertEqual(s.chase.markerOpacity(at: time), 0.32)
            XCTAssertLessThanOrEqual(s.chase.opacity, 0.58)
        }
        s.observe(input(start, false, 1), at: t + 6.01)
        XCTAssertEqual(s.chase.lastPounce, -.infinity)
        for mode in 0...4 {
            var idle = scene()
            var sample = input(start)
            sample.otherHeld = mode == 0
            for i in 0...320 {
                let time = Double(i) / 30
                idle.observe(sample, at: time, enabled: mode != 1)
                _ = idle.advance(to: time, reducedMotion: mode == 2, lowPower: mode == 3)
                if mode == 4, i == 60 { idle.observe(input(start, true, 1), at: time) }
                if mode == 4, i >= 60 { sample = input(start, true, 1) }
                if mode != 4 || i >= 60 { XCTAssertFalse(idle.playing) }
                XCTAssertNil(idle.toy)
            }
        }
    }

    func testStartupHoldAndAuxiliaryDragYieldWithoutAFalseClick() {
        for left in [false, true] {
            var sample = input(start, left, 2)
            sample.otherHeld = !left
            var s = DesktopScene(input: sample, bounds: desk, size: .small, at: 0, seed: 7)
            for i in 0..<410 {
                let t = Double(i)/60
                let point = CGPoint(x: start.x + min(110, CGFloat(i)), y: start.y)
                sample = input(point, left, 2)
                sample.otherHeld = !left
                s.observe(sample, at: t)
                _ = s.advance(to: t)
                XCTAssertTrue(s.chase.dragging)
                XCTAssertLessThanOrEqual(s.chase.opacity, 0.58)
                XCTAssertNil(s.chase.stationaryDuration(at: t))
                XCTAssertNil(s.toy)
            }
            s.observe(input(sample.point, false, 2), at: 7)
            XCTAssertFalse(s.chase.dragging)
            XCTAssertFalse(s.chase.pressed)
            XCTAssertEqual(s.chase.lastPounce, -.infinity)
        }
    }

    @MainActor func testMetalCropAtFullSpeedAndDuringPickupAcrossSizes() async throws {
        let artist = try Artist(model: .tennis, desktopOnly: true)
        let wide = CGRect(x: -2600, y: -1600, width: 5200, height: 3200)
        for size in DesktopSize.allCases {
            var scene = DesktopScene(input: input(CGPoint(x: -2210, y: 182)), bounds: wide,
                                     size: size, at: 0, seed: 7)
            var phases = Set<String>()
            var samples = 0, fastest = 0, minSolid = Int.max, edge = 0, minRed = Int.max
            for i in 0...1200 {
                let t = Double(i)/60
                let p = i < 196 ? CGPoint(x: 2000, y: 182) : start
                scene.observe(input(p), at: t)
                let pose = scene.advance(to: t)
                let speed = length(scene.chase.velocity)
                let phase = scene.visit?.phase.rawValue ?? scene.chase.phase.rawValue
                let first = phases.insert(phase).inserted
                let check = first || (speed > 880 && i.isMultiple(of: 9)) ||
                    (scene.playing && i.isMultiple(of: 17)) ||
                    (scene.chase.phase == .leaping && i.isMultiple(of: 4))
                guard check else { continue }
                if speed > 880 { fastest += 1 }
                let center = CGPoint(x: floor(scene.center.x), y: floor(scene.center.y))
                let frame = scene.aligned(pose, panelCenter: center)
                for scale in 1...2 {
                    let n = Int(size.canvasSide) * scale
                    let data = try artist.render(frame, width: n, height: n, quality: 0)
                    var solid = 0, red = 0
                    data.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
                        for j in 0..<(n*n) {
                            let a = p[4*j+3]
                            if a > 20 && (j < n || j >= n*(n-1) || j%n == 0 || j%n == n-1) { edge += 1 }
                            if a == 255 { solid += 1 }
                            let r = Int(p[4*j+2])
                            if r > 83, r > Int(p[4*j+1])*2, r > Int(p[4*j])*2 { red += 1 }
                        }
                    }
                    minRed = min(minRed, red)
                    minSolid = min(minSolid, solid)
                    samples += 1
                }
            }
            print("Motion crop \(size) frames \(samples) high speed poses \(fastest) min solid \(minSolid) min collar \(minRed) edge \(edge)")
            XCTAssertTrue(phases.isSuperset(of: ["noticing","turning","leaping","playing","backingAway","resting"]))
            XCTAssertGreaterThan(fastest, 5)
            XCTAssertGreaterThan(minSolid, 112)
            XCTAssertGreaterThan(minRed, 0)
            XCTAssertEqual(edge, 0)
        }
    }

    func testHighSpeedProjectedToeContactsAndLegReachInActualChase() {
        let wide = CGRect(x: -2450, y: -780, width: 4900, height: 1560)
        for size in DesktopSize.allCases {
            let a = CGPoint(x: -2200.25, y: -110.75)
            var s = DesktopScene(input: input(a), bounds: wide, size: size, at: 0, seed: 7)
            var old = [V2?](repeating: nil, count: 4)
            var last: Companion?
            var peak: Float = 0, maxDelta: Float = 0, reach: Float = 0, drift: Float = 0
            var locked = 0, fast = 0, touchdowns = 0, changing = 0
            for tick in 0...1540 {
                let t = Double(tick) / 120
                let target: CGPoint
                switch tick {
                case ..<420: target = CGPoint(x: 1911.375, y: 117.25)
                case ..<732: target = CGPoint(x: -2060, y: 685)
                case ..<1000: target = CGPoint(x: 476, y: -617)
                default: target = CGPoint(x: -685, y: 488)
                }
                s.observe(input(target), at: t, enabled: false)
                let frame = s.advance(to: t)
                let speed = length(s.chase.velocity)
                peak = max(peak, speed)
                if speed > 850 { fast += 1 }
                let actor = frame.actor
                let skin = actor.skin(model: .tennis)
                for i in 0..<4 {
                    if let last {
                        let delta = length(actor.paws[i] - last.paws[i])
                        maxDelta = max(maxDelta, delta)
                        if i == 0 && speed > 850 && delta > 0.01 { changing += 1 }
                    }
                    reach = max(reach, length(plane(actor.paws[i]) - plane(Companion.homes[i])))
                    guard actor.paws[i].y == 0 && !actor.sitting else { old[i] = nil; continue }
                    let toe = skin[Bone.limb(i)+3] * F4(Companion.homes[i]+V3(0.18,0,0),1)
                    let ground = rotate2(V2(toe.x,toe.z),actor.heading)
                    let y = toe.y*cos(frame.elevation) - ground.y*sin(frame.elevation)
                    let root = V2(Float(s.center.x), Float(s.center.y))
                    let foot = root + V2(ground.x,y) * Float(size.pointsPerUnit)
                    if let previous = old[i] {
                        if speed > 0 { locked += 1 }
                        drift = max(drift, distance(foot, previous))
                    } else if speed > 850 { touchdowns += 1 }
                    old[i] = foot
                }
                last = actor
            }
            print("Integrated chase \(size) speed \(peak) fast ticks \(fast) moving paw \(changing) touchdowns \(touchdowns) locked \(locked) drift \(drift) paw delta \(maxDelta) reach \(reach)")
            XCTAssertGreaterThan(peak, 900)
            XCTAssertGreaterThan(fast, 100)
            XCTAssertGreaterThan(changing, fast / 2)
            XCTAssertGreaterThan(touchdowns, 12)
            XCTAssertLessThan(reach, 1.22)
            XCTAssertLessThan(maxDelta, 0.32)
            XCTAssertGreaterThan(locked, 100)
            XCTAssertLessThan(drift, 0.001)
        }
    }
}
