import BallSafety
import XCTest

private final class Fake: CursorConnection {
    var seen = true
    var background = true
    var hideOK = true
    var showOK = true
    var calls = [String]()
    func allowBackground(_ enabled: Bool) -> Bool {
        calls.append(enabled ? "enable" : "disable")
        return background
    }
    func visible() -> Bool { seen }
    func hide() -> Bool {
        calls.append("hide")
        if hideOK { seen = false }
        return hideOK
    }
    func show() -> Bool {
        calls.append("show")
        if showOK { seen = true }
        return showOK
    }
}

final class LeaseTests: XCTestCase {
    func testCannotStealAnAlreadyHiddenCursor() {
        let f = Fake()
        f.seen = false
        let l = CursorLease(f)
        XCTAssertEqual(l.acquire(), .occupied)
        XCTAssertTrue(l.release())
        XCTAssertTrue(f.calls.isEmpty)
    }

    func testMissingSPI() {
        let f = Fake()
        f.background = false
        let l = CursorLease(f)
        XCTAssertEqual(l.acquire(), .unsupported)
        XCTAssertTrue(l.release())
        XCTAssertEqual(f.calls, ["enable"])
    }

    func testFailedHideNeverShows() {
        let f = Fake()
        f.hideOK = false
        let l = CursorLease(f)
        XCTAssertEqual(l.acquire(), .failed)
        XCTAssertTrue(l.release())
        XCTAssertEqual(f.calls, ["enable", "hide", "disable"])
    }

    func testOneCountEvenOnMultipleReassertions() {
        let f = Fake()
        let l = CursorLease(f)
        XCTAssertNil(l.acquire())
        XCTAssertEqual(l.acquire(), .failed)
        for i in 1...2 {
            f.seen = true
            XCTAssertNil(l.verify(at: Double(i) * 0.1))
            XCTAssertTrue(l.ownsHide)
        }
        f.seen = true
        XCTAssertEqual(l.verify(at: 0.3), .unstable)
        XCTAssertTrue(l.release())
        XCTAssertTrue(l.release())
        XCTAssertEqual(f.calls, ["enable", "hide", "show", "hide", "show", "hide", "show", "disable"])
    }

    func testShowFailureRetainsResponsibility() {
        let f = Fake()
        let l = CursorLease(f)
        XCTAssertNil(l.acquire())
        f.showOK = false
        XCTAssertFalse(l.release())
        XCTAssertTrue(l.ownsHide)
        f.showOK = true
        XCTAssertTrue(l.release())
        XCTAssertFalse(l.ownsHide)
        XCTAssertTrue(l.release())
        XCTAssertEqual(f.calls, ["enable", "hide", "show", "show", "disable"])
    }

    func testDeadlineAndBacklogCannotExtendLease() {
        var w = Watchdog(start: 1, deadline: 1.5)
        XCTAssertFalse(w.armed)
        XCTAssertNil(w.check(at: 1.2, pulse: true, chord: false))
        XCTAssertTrue(w.armed)
        XCTAssertEqual(w.check(at: 1.5, pulse: true, chord: false), .expired)
        var stalled = Watchdog(start: 2, deadline: nil)
        XCTAssertEqual(stalled.check(at: 2.4, pulse: true, chord: false), .noHeartbeat)
    }

    func testEmergencyChordMustBeHeldContinuously() {
        var w = Watchdog(start: 0, deadline: nil)
        for (t, chord) in [(0.1, true), (0.3, true), (0.4, false), (0.5, true), (0.7, true)] {
            XCTAssertNil(w.check(at: t, pulse: true, chord: chord))
        }
        XCTAssertEqual(w.check(at: 0.91, pulse: true, chord: true), .emergency)
    }
}
