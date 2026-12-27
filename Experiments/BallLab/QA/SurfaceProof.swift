// Only built into the guarded QA harness. No mouse event, monitor, lease or
// pointer action. Both visible panels must fit inside this process's whiteboard.
import AppKit
import BallSafety
import RedCollarKit
import QuartzCore

@MainActor final class SurfaceProof {
    private let view: BallPresentation
    private let session: BallSession
    private let frame: CGRect
    private let field: CGRect
    private let original: CGPoint
    private let destination: CGPoint
    private let hit: Int
    private let releaseHit: Int
    private var now: Double = 0
    private var signalled = false

    private static func sample(_ p: CGPoint) -> DesktopInput {
        DesktopInput(point: p, held: false, leftPressCount: 0)
    }

    init(session: BallSession, screen: NSScreen, board: CGRect) throws {
        guard !session.running, session.owner == nil, board.width == 330, board.height == 204 else {
            throw CocoaError(.coderInvalidValue)
        }
        self.session = session
        frame = screen.frame
        field = CGRect(x: board.minX, y: frame.maxY - board.maxY, width: board.width, height: board.height)
            .intersection(screen.visibleFrame).insetBy(dx: 2, dy: 3)
        guard field.height >= 157, field.width > 302 else { throw CocoaError(.coderInvalidValue) }
        original = CGPoint(x: floor(field.minX) + 103.375, y: floor(field.midY) - 14.25)
        destination = CGPoint(x: floor(field.maxX) - 24.75, y: floor(field.midY) + 3.25)
        hit = NSWindow.windowNumber(at: original, belowWindowWithWindowNumber: 0)
        releaseHit = NSWindow.windowNumber(at: destination, belowWindowWithWindowNumber: 0)
        view = BallPresentation(input: Self.sample(original), bounds: field, size: .large, at: 0,
                                scale: screen.backingScaleFactor, ball: session.ball, ballPanel: session.ballPanel,
                                dogPanel: session.dogPanel, seed: 7)
    }

    private func point(_ p: CGPoint) -> String { "\(p.x) \(frame.maxY - p.y)" }

    private func validate(_ target: CGPoint, _ carrying: Bool) -> Bool {
        !session.running && !session.armed && session.owner == nil && session.ball.valid(at: target)
            && session.ball.showingToy == carrying && session.ballPanel.frame.width == (carrying ? 128 : 26)
            && field.contains(session.dogPanel.frame) && field.contains(session.ballPanel.frame)
            && session.ballPanel.ignoresMouseEvents && session.dogPanel.ignoresMouseEvents
            && !session.ballPanel.canBecomeKey && !session.dogPanel.canBecomeKey
            && NSWindow.windowNumber(at: original, belowWindowWithWindowNumber: 0) == hit
            && NSWindow.windowNumber(at: destination, belowWindowWithWindowNumber: 0) == releaseHit
    }

    func stage(safe: () -> Bool) throws {
        // Seek while hidden. Only the final pose and its interruption are
        // displayed. The test clock is separate from the 1 s watchdog test.
        for i in 0...250 {
            now = Double(i) / 30
            guard view.observe(Self.sample(original), at: now, notified: false, enabled: true),
                  let pose = view.advance(to: now, reducedMotion: false, lowPower: false)
            else { throw CocoaError(.coderInvalidValue) }
            if view.scene.visit?.phase == .playing {
                guard validate(original, true), safe(), EnvironmentCheck.check() == nil
                else { throw CocoaError(.coderInvalidValue) }
                session.dogPanel.orderFrontRegardless()
                session.ballPanel.orderFrontRegardless()
                session.ballPanel.displayIfNeeded()
                try session.dog.render(pose, scale: 1)
                CATransaction.flush()
                return
            }
        }
        throw CocoaError(.coderInvalidValue)
    }

    func report() throws {
        guard !signalled, session.dog.completed > 0, session.ballPanel.presentable,
              session.dogPanel.presentable else { return }
        guard validate(original, true), let toy = view.scene.toy, toy.grip == 1 else {
            throw CocoaError(.coderInvalidValue)
        }
        signalled = true
        tell("CARRY \(point(original)) \(point(toy.center)) noLease=true sameHit=true inside=true")
    }

    func interrupt() throws {
        let center = view.scene.center
        guard signalled, view.observe(Self.sample(destination), at: now + 0.0005, notified: true, enabled: true),
              view.scene.center == center, view.scene.toy == nil, validate(destination, false)
        else { throw CocoaError(.coderInvalidValue) }
        CATransaction.flush()
        tell("RETURN \(point(destination)) noLease=true sameHit=true inside=true noDraw=true")
    }

    func close() {
        session.ballPanel.orderOut(nil)
        session.dogPanel.orderOut(nil)
    }
}
