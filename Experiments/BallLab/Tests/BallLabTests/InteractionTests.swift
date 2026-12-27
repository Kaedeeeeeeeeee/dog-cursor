import AppKit
import BallSafety
import RedCollarKit
import XCTest
@testable import BallLab

final class InteractionTests: XCTestCase {
    func testNoSyntheticOrUnknownLocalProof() {
        for name in ["UURemoteServer", "RustDesk", "screensharingd", "ARDAgent", "remoting_host",
                     "TeamViewer_Service", "ToDesk", "AnyDesk", "SunloginClient", "TailRemote"] {
            XCTAssertEqual(SourceCheck.classify(pid: 17, name: name, recentHardware: true), .remote)
        }
        XCTAssertEqual(SourceCheck.classify(pid: 21, name: "", recentHardware: true), .unknown)
        XCTAssertEqual(SourceCheck.classify(pid: 99, name: "WindowServer", recentHardware: true), .local)
        XCTAssertEqual(SourceCheck.classify(pid: 0, name: "", recentHardware: true), .local)
        XCTAssertEqual(SourceCheck.classify(pid: 0, name: "", recentHardware: false), .unknown)
        XCTAssertEqual(SourceCheck.classify(pid: 22, name: "Other", recentHardware: true), .unknown)
    }

    func testNoJumpAtScreenSeam() {
        let left = ScreenGeometry(frame: .init(x: -1600, y: -120, width: 1600, height: 1020), work: .zero, scale: 1)
        let right = ScreenGeometry(frame: .init(x: 0, y: 0, width: 1440, height: 900), work: .zero, scale: 2)
        XCTAssertTrue(left.contains(.init(x: -0.5, y: 900)))
        XCTAssertFalse(left.contains(.init(x: 0, y: 900)))
        XCTAssertTrue(right.contains(.init(x: 0, y: 900)))
        XCTAssertFalse(right.contains(.init(x: 1, y: 900.1)))
        XCTAssertFalse(right.contains(.init(x: 1440, y: 2)))
        XCTAssertFalse(right.contains(.init(x: 0, y: 0)))
        XCTAssertFalse(right.contains(.init(x: CGFloat.nan, y: 2)))
    }

    func testSubframeClickAndCounterWrap() {
        func sample(_ n: UInt32, _ down: Bool) -> DesktopInput {
            DesktopInput(point: CGPoint(x: 800, y: 400), held: down, leftPressCount: n)
        }
        var scene = DesktopScene(input: sample(.max, false), bounds: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                 size: .medium, at: 0)
        scene.observe(sample(0, false), at: 0.01)
        XCTAssertEqual(scene.chase.lastPounce, 0.01)
        scene.observe(sample(0, false), at: 0.02)
        scene.observe(sample(1, true), at: 0.03)
        XCTAssertTrue(scene.chase.pressed)
        XCTAssertEqual(scene.chase.lastPounce, 0.01)
        scene.observe(sample(1, false), at: 0.04)
        XCTAssertFalse(scene.chase.pressed)
        XCTAssertEqual(scene.chase.lastPounce, 0.04)
        scene.observe(sample(2, false), at: 0.05)
        XCTAssertEqual(scene.chase.lastPounce, 0.05)
    }

    func testLockSurvivesSecondAttemptAndReleasesOnExit() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: path) }
        var lock = InstanceLock(directory: path)
        XCTAssertNotNil(lock)
        XCTAssertNil(InstanceLock(directory: path))
        XCTAssertNil(InstanceLock(directory: path))
        lock = nil
        XCTAssertNotNil(InstanceLock(directory: path))
    }

    @MainActor func testFullFeltAndPrecisionOpeningAtBothDensities() async throws {
        for scale in [1, 2] {
            for precision in [false, true] {
                let art = try XCTUnwrap(BallView.raster(scale: CGFloat(scale), precision: precision))
                let n = 26 * scale
                XCTAssertEqual(art.width, n)
                XCTAssertEqual(art.height, n)
                let data = try XCTUnwrap(art.dataProvider?.data)
                let bytes = try XCTUnwrap(CFDataGetBytePtr(data))
                func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int, Int) {
                    let i = y * art.bytesPerRow + x * 4
                    return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]), Int(bytes[i + 3]))
                }
                XCTAssertEqual(pixel(0, 0).3, 0)
                XCTAssertEqual(pixel(n / 2, n / 2).3, precision ? 0 : 255)
                var green = 0
                for x in 0..<n {
                    for y in 0..<n {
                        let (r, g, b, a) = pixel(x, y)
                        if g > r + 12 && g > b + 50 && a > 200 { green += 1 }
                    }
                }
                XCTAssertGreaterThan(green, (precision ? 40 : 130) * scale * scale)
            }
        }
    }

    @MainActor func testHiddenPanelsNeverQualifyAndFractionalHotSpotIsExact() async {
        _ = NSApplication.shared
        let marker = BallView()
        let surface = FloatingSurface(view: marker, level: NSWindow.Level.popUpMenu.rawValue + 8)
        XCTAssertFalse(surface.presentable)
        XCTAssertFalse(surface.canBecomeKey)
        XCTAssertFalse(surface.canBecomeMain)
        XCTAssertTrue(surface.ignoresMouseEvents)
        XCTAssertNil(marker.hitTest(.init(x: 13, y: 13)))
        for x in [-1899.75, -0.5, 0.0, 0.01, 117.125, 1919.94] {
            for y in [-97.25, 0.0, 500.313, 1080.0] {
                for scale: CGFloat in [1, 2] {
                    for down in [false, true] {
                        let p = CGPoint(x: x, y: y)
                        XCTAssertTrue(marker.place(p, on: surface, scale: scale, precision: down))
                        XCTAssertTrue(marker.valid(at: p))
                        XCTAssertFalse(surface.presentable)
                    }
                }
            }
        }
        XCTAssertFalse(marker.place(.zero, on: surface, scale: 0, precision: false))
        XCTAssertFalse(marker.place(.init(x: CGFloat.nan, y: 4), on: surface, scale: 2, precision: true))
    }
}
