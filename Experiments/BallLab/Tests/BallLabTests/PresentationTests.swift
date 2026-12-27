import AppKit
import XCTest
@testable import RedCollarKit
@testable import BallLab

/// No BallSession.begin(), visible window, cursor API, monitor or event injection.
@MainActor final class PresentationTests: XCTestCase {
    private let desk = CGRect(x: -1750, y: -1100, width: 2490, height: 1740)
    private let pointer = CGPoint(x: -830.625, y: -431.25)

    private func sample(_ p: CGPoint, held: Bool = false, clicks: UInt32 = 0) -> DesktopInput {
        DesktopInput(point: p, held: held, leftPressCount: clicks)
    }

    private func make(_ size: DesktopSize, scale: CGFloat) -> (BallPresentation, BallView, FloatingSurface, FloatingSurface) {
        _ = NSApplication.shared
        let ball = BallView()
        let marker = FloatingSurface(view: ball, level: NSWindow.Level.popUpMenu.rawValue + 8)
        let side = size.canvasSide
        let dog = FloatingSurface(view: NSView(frame: CGRect(x: 0, y: 0, width: side, height: side)),
                                  level: NSWindow.Level.mainMenu.rawValue - 1)
        let presentation = BallPresentation(input: sample(pointer), bounds: desk, size: size,
                                            at: 0, scale: scale, ball: ball, ballPanel: marker, dogPanel: dog, seed: 7)
        return (presentation, ball, marker, dog)
    }

    private func colors(_ layer: CALayer) throws -> (green: Int, light: Int, dark: Int) {
        let contents = try XCTUnwrap(layer.contents)
        XCTAssertEqual(CFGetTypeID(contents as CFTypeRef), CGImage.typeID)
        let image = contents as! CGImage
        let data = try XCTUnwrap(image.dataProvider?.data)
        let bytes = try XCTUnwrap(CFDataGetBytePtr(data))
        var green = 0, light = 0, dark = 0
        for x in 0..<image.width {
            for y in 0..<image.height {
                let i = y * image.bytesPerRow + x * 4
                guard bytes[i+3] > 165 else { continue }
                let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
                if g > r + 12 && g > b + 40 { green += 1 }
                if min(r,g,b) > 190 { light += 1 }
                if max(r,g,b) < 80 { dark += 1 }
            }
        }
        return (green, light, dark)
    }

    func testFullVisitUsesOneLayerAndARealOpaqueSightAtEveryDensity() async throws {
        for size in DesktopSize.allCases {
            for scale: CGFloat in [1,2] {
                let (v, ball, marker, dog) = make(size, scale: scale)
                let layers = try XCTUnwrap(ball.layer?.sublayers)
                XCTAssertEqual(layers.count, 2)
                var carries = 0, maxRise: CGFloat = 0, minGreen = Int.max
                var phases = Set<String>()
                var t = 0.0
                while t < 15 {
                    XCTAssertTrue(v.observe(sample(pointer), at: t, notified: false, enabled: true))
                    let fps = v.scene.cadence(at: t)
                    if fps == 0 { break }
                    let wasCarrying = ball.showingToy
                    let frame = try XCTUnwrap(v.advance(to: t, reducedMotion: false, lowPower: false))
                    XCTAssertNil(frame.ball)
                    XCTAssertNil(frame.cursor)
                    if let step = v.scene.visit { phases.insert(step.phase.rawValue) }
                    XCTAssertTrue(ball.valid(at: pointer))
                    XCTAssertFalse(ball.valid(at: CGPoint(x: pointer.x + 0.5, y: pointer.y)))
                    XCTAssertFalse(marker.presentable || dog.presentable)
                    XCTAssertTrue(marker.ignoresMouseEvents && dog.ignoresMouseEvents)
                    XCTAssertNil(ball.hitTest(.zero))
                    XCTAssertEqual(ball.hotSpot, pointer)
                    XCTAssertEqual(ball.visualCenter, v.scene.toy?.center ?? pointer)
                    XCTAssertEqual(marker.frame.width, v.scene.toy == nil ? 26 : 128)
                    XCTAssertEqual(marker.frame.height, marker.frame.width)
                    XCTAssertEqual(dog.frame.width, size.canvasSide)
                    XCTAssertEqual(dog.frame.height, size.canvasSide)
                    XCTAssertEqual(dog.frame.midX + CGFloat(frame.anchor.x - 0.5)*size.canvasSide,
                                   v.scene.center.x, accuracy: 0.0001)
                    XCTAssertEqual(dog.frame.midY - CGFloat(frame.anchor.y - 0.5)*size.canvasSide,
                                   v.scene.center.y, accuracy: 0.0001)
                    XCTAssertTrue(layers[1].isHidden == (v.scene.toy == nil))
                    XCTAssertFalse(layers[0].isHidden)
                    if let toy = v.scene.toy {
                        if !wasCarrying {
                            carries += 1
                            let cross = try colors(layers[1])
                            XCTAssertEqual(cross.green, 0)
                            XCTAssertGreaterThan(cross.dark, 4)
                            XCTAssertGreaterThan(cross.light, 4)
                        }
                        XCTAssertTrue(ball.bounds.contains(layers[0].frame))
                        XCTAssertTrue(ball.bounds.contains(layers[1].frame))
                        minGreen = min(minGreen, try colors(layers[0]).green)
                        maxRise = max(maxRise, toy.center.y - pointer.y)
                    }
                    t += 1 / Double(fps)
                }
                print("Ball surface \(size) @\(scale)x carries \(carries) lift \(maxRise) min felt \(minGreen) sleep \(t)")
                XCTAssertEqual(phases.count, 7)
                XCTAssertEqual(carries, 1)
                XCTAssertGreaterThan(minGreen, 3)
                XCTAssertGreaterThan(maxRise, size.pointsPerUnit)
                XCTAssertLessThan(t, 15)
                XCTAssertFalse(ball.showingToy)
                XCTAssertTrue(ball.valid(at: pointer))
                XCTAssertEqual(v.scene.chase.phase, .resting)
            }
        }
    }

    private func pickup() throws -> (BallPresentation, BallView, FloatingSurface, Double) {
        let (v, ball, panel, _) = make(.large, scale: 2)
        for i in 0..<300 {
            let t = Double(i)/30
            XCTAssertTrue(v.observe(sample(pointer), at: t, notified: false, enabled: true))
            _ = try XCTUnwrap(v.advance(to: t, reducedMotion: false, lowPower: false))
            if v.scene.visit?.phase == .playing { return (v, ball, panel, t) }
        }
        throw CocoaError(.coderInvalidValue)
    }

    func testAnyInputRestoresHotspotBeforeTheNextDrawableAndDoesNotRewind() async throws {
        for mode in 0...7 {
            let (v, ball, panel, t) = try pickup()
            let center = v.scene.center
            var input = sample(pointer)
            switch mode {
            case 0: input = sample(CGPoint(x: 112.25, y: 486.75))
            case 1: input = sample(pointer, held: true, clicks: 1)
            case 2: input = sample(pointer, clicks: 1)
            case 3: input.otherHeld = true
            case 4: input.otherPressCount = 1
            case 5: input.movementCount = 2
            default: break
            }
            XCTAssertTrue(v.observe(input, at: t + 0.0005, notified: mode == 6, enabled: mode != 7))
            XCTAssertEqual(v.scene.center, center)
            XCTAssertFalse(v.scene.playing || ball.showingToy)
            XCTAssertTrue(ball.valid(at: input.point))
            XCTAssertEqual(ball.visualCenter, input.point)
            XCTAssertEqual(panel.frame.size, CGSize(width: 26, height: 26))
            let layers = try XCTUnwrap(ball.layer?.sublayers)
            XCTAssertEqual(layers.count, 2)
            XCTAssertTrue(layers[1].isHidden)
            XCTAssertGreaterThan(try colors(layers[0]).green, 70)
        }
    }

    func testHiddenOrDisplacedHotspotAndMissingFeltFailValidation() async throws {
        let (_, ball, panel, _) = try pickup()
        defer { withExtendedLifetime(panel) {} }
        let parts = try XCTUnwrap(ball.layer?.sublayers)
        XCTAssertTrue(ball.valid(at: pointer))
        parts[1].isHidden = true
        XCTAssertFalse(ball.valid(at: pointer))
        parts[1].isHidden = false
        parts[1].position.x += 0.125
        XCTAssertFalse(ball.valid(at: pointer))
        parts[1].position.x -= 0.125
        XCTAssertTrue(ball.valid(at: pointer))
        parts[0].contents = nil
        XCTAssertFalse(ball.valid(at: pointer))
    }
}
