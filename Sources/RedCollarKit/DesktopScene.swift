import Foundation

/// Motion cues only. Reconcile a very short click that fell between timer
/// samples using the left-down count. Never create or post an input event.
struct DesktopButtons {
    private var count: UInt32
    private var ready: Bool
    private var pressed = false

    init(count: UInt32, held: Bool) {
        self.count = count
        ready = !held
    }

    mutating func sample(count: UInt32, held: Bool) -> (down: Bool, tap: Bool) {
        let changed = self.count != count
        self.count = count
        if !ready {
            ready = !held
            return (false, false)
        }
        let tap = changed && !held && !pressed
        pressed = held
        return (held, tap)
    }
}

public struct DesktopInput: Equatable {
    public let point: CGPoint
    public let held: Bool
    public let leftPressCount: UInt32
    public var otherHeld: Bool
    public var otherPressCount: UInt32
    public var movementCount: UInt32

    public init(point: CGPoint, held: Bool, leftPressCount: UInt32, otherHeld: Bool = false,
                otherPressCount: UInt32 = 0, movementCount: UInt32 = 0) {
        self.point = point
        self.held = held
        self.leftPressCount = leftPressCount
        self.otherHeld = otherHeld
        self.otherPressCount = otherPressCount
        self.movementCount = movementCount
    }
}

/// The exact same arbitration runs in the overlay and offscreen replay.
/// Input is synchronous. Only the dog and the optional stationary visit
/// wait for the display clock.
public struct DesktopScene {
    public private(set) var chase: DesktopChase
    public private(set) var visit: DesktopBallPlay.Output?
    private var buttons: DesktopButtons
    private var input: DesktopInput
    private var play: DesktopBallPlay
    private var lastDraw: TimeInterval
    private var permitsPlay = true

    public var center: CGPoint { visit?.center ?? chase.center }
    public var toy: DesktopBallPlay.Toy? { visit?.toy }
    public var playing: Bool { play.active }

    public init(input: DesktopInput, bounds: CGRect, size: DesktopSize, at time: TimeInterval,
                seed: UInt64 = .random(in: 0 ... .max)) {
        self.input = input
        lastDraw = time
        buttons = DesktopButtons(count: input.leftPressCount, held: input.held)
        chase = DesktopChase(pointer: input.point, bounds: bounds, size: size, at: time)
        play = DesktopBallPlay(seed: seed)
    }

    private mutating func interrupt(at now: TimeInterval) {
        if play.active, let visit { chase.resume(from: visit, at: now) }
        play.interrupt(at: now)
        visit = nil
    }

    public mutating func changeDisplay(to bounds: CGRect, occupied: CGRect?, at now: TimeInterval) {
        interrupt(at: now)
        chase.setWorkArea(bounds, occupied: occupied)
    }

    /// A click or round trip may have ended between two renders. Never
    /// leave the ball in a stale mouth until the next drawable is available.
    @discardableResult
    public mutating func observe(_ sample: DesktopInput, at now: TimeInterval,
                                 notified: Bool = false, enabled: Bool = true) -> Bool {
        let changed = sample != input || notified
        let stale = play.active && (now < lastDraw || now - lastDraw > 0.35)
        let cancel = changed || stale || (permitsPlay && !enabled)
        permitsPlay = enabled
        if cancel { interrupt(at: now) }
        input = sample
        let press = buttons.sample(count: sample.leftPressCount, held: sample.held)
        let yielding = sample.otherHeld || (sample.held && !press.down)
        if press.tap && !yielding { chase.observe(sample.point, leftDown: true, at: now) }
        chase.observe(sample.point, leftDown: press.down, at: now, activity: changed, yieldingToDrag: yielding)
        return cancel
    }

    public func cadence(at now: TimeInterval, reducedMotion: Bool = false, lowPower: Bool = false) -> Int {
        let hz = chase.framesPerSecond(at: now, reducedMotion: reducedMotion, lowPower: lowPower)
        return play.active ? max(30, hz) : hz
    }

    public mutating func advance(to now: TimeInterval, reducedMotion: Bool = false, lowPower: Bool = false) -> PortraitFrame {
        let enabled = permitsPlay && !input.held && !input.otherHeld && !reducedMotion && !lowPower
        if play.active && (!enabled || now - lastDraw > 0.35) { interrupt(at: now) }
        lastDraw = now
        chase.advance(to: now, reducedMotion: reducedMotion)
        let base = chase.frame(at: now, reducedMotion: reducedMotion)
        // The 1.65 s decision starts when the *dog* has settled too.
        // An active visit keeps its own pose while the base finishes sitting.
        let idle = chase.stationaryDuration(at: now)
        visit = play.sample(at: now, pointer: input.point, home: chase.center,
                            bounds: chase.bounds, size: chase.size, base: base,
                            allowed: enabled && (play.active || idle != nil), stationaryFor: idle)
        return visit?.frame ?? base
    }

    /// NSWindow rounds the panel origin. The projected paws, nose and ball
    /// need the fractional remainder, including on negative-origin screens.
    public func aligned(_ frame: PortraitFrame, panelCenter: CGPoint) -> PortraitFrame {
        var pose = frame
        pose.anchor.x += Float((center.x - panelCenter.x) / chase.size.canvasSide)
        pose.anchor.y -= Float((center.y - panelCenter.y) / chase.size.canvasSide)
        return pose
    }
}
