import AppKit
import BallSafety
import RedCollarKit
import QuartzCore

/// All presentation, no system cursor or event source. Hidden surface tests
/// and the real session use the same immediate marker and dog frame paths.
@MainActor final class BallPresentation {
    private(set) var scene: DesktopScene
    private let ball: BallView
    private let ballPanel: FloatingSurface
    private let dogPanel: FloatingSurface
    private let scale: CGFloat

    init(input: DesktopInput, bounds: CGRect, size: DesktopSize, at now: TimeInterval, scale: CGFloat,
         ball: BallView, ballPanel: FloatingSurface, dogPanel: FloatingSurface, seed: UInt64 = .random(in: 0 ... .max)) {
        scene = DesktopScene(input: input, bounds: bounds, size: size, at: now, seed: seed)
        self.ball = ball
        self.ballPanel = ballPanel
        self.dogPanel = dogPanel
        self.scale = scale
    }

    func observe(_ input: DesktopInput, at now: TimeInterval, notified: Bool, enabled: Bool) -> Bool {
        let changed = scene.observe(input, at: now, notified: notified, enabled: enabled)
        if changed || ball.hotSpot != input.point {
            let releasing = ball.showingToy
            guard ball.place(input.point, on: ballPanel, scale: scale, precision: input.held || input.otherHeld,
                             toy: scene.toy) else { return false }
            if scene.chase.opacity < dogPanel.alphaValue { dogPanel.alphaValue = scene.chase.opacity }
            if releasing { CATransaction.flush() }
        }
        return true
    }

    func advance(to now: TimeInterval, reducedMotion: Bool, lowPower: Bool) -> PortraitFrame? {
        let pose = scene.advance(to: now, reducedMotion: reducedMotion, lowPower: lowPower)
        if scene.toy != nil || ball.showingToy {
            guard ball.place(scene.chase.pointer, on: ballPanel, scale: scale, precision: false,
                             toy: scene.toy) else { return nil }
        }
        dogPanel.move(to: scene.center)
        let alpha = scene.chase.opacity
        if dogPanel.alphaValue != alpha { dogPanel.alphaValue = alpha }
        return scene.aligned(pose, panelCenter: CGPoint(x: dogPanel.frame.midX, y: dogPanel.frame.midY))
    }
}

/// The helper lease remains independent of animation cadence. A borrowed
/// ball always leaves a validated neutral sight at the physical hotspot.
@MainActor final class BallSession {
    let ball = BallView()
    let ballPanel: FloatingSurface
    let dog: CompanionView
    let dogPanel: FloatingSurface
    private let size: DesktopSize
    private let duration: TimeInterval?
    private var timer: Timer?
    private var timerHz = 0
    private var monitor: Any?
    private var source = SourceCheck()
    private var screen: ScreenGeometry?
    private var presentation: BallPresentation?
    private var rescue = RescueChord()
    private var waitUntil = 0.0
    private var firstFrame = 0.0
    private var nextDogFrame = 0.0
    private var nextEnvironmentCheck = 0.0
    private var nextPulse = 0.0
    private var nextTitle = 0.0
    private var reducedMotion = false
    private var lowPower = false
    private var stopping = false
    private(set) var deadline: TimeInterval?
    private(set) var owner: GuardOwner?
    private(set) var armed = false
    private(set) var running = false
    var onStatus: ((String) -> Void)?
    var onStop: ((StopReason) -> Void)?

    init(artist: Artist, size: DesktopSize, duration: TimeInterval?) {
        self.size = size
        self.duration = duration
        dog = CompanionView(artist: artist, side: size.canvasSide)
        dogPanel = FloatingSurface(view: dog, level: NSWindow.Level.mainMenu.rawValue - 1)
        ballPanel = FloatingSurface(view: ball, level: NSWindow.Level.popUpMenu.rawValue + 8)
    }

    private func sample(at point: CGPoint) -> DesktopInput {
        func count(_ type: CGEventType) -> UInt32 {
            CGEventSource.counterForEventType(.combinedSessionState, eventType: type)
        }
        let mask = NSEvent.pressedMouseButtons
        return DesktopInput(point: point, held: mask & 1 != 0, leftPressCount: count(.leftMouseDown),
                            otherHeld: mask & ~1 != 0,
                            otherPressCount: count(.rightMouseDown) &+ count(.otherMouseDown),
                            movementCount: count(.mouseMoved) &+ count(.scrollWheel))
    }

    func begin() {
        guard !running, !stopping else { return }
        running = true
        guard !Safety.rescuePressed else { stop(.emergency); return }
        if let failure = EnvironmentCheck.check() { stop(failure); return }
        waitUntil = Safety.now + 8
        reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                       .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                       .otherMouseDown, .otherMouseUp, .scrollWheel]
        ) { [weak self] event in
            self?.handle(event)
        }
        guard monitor != nil else { stop(.noLocalInput); return }
        onStatus?("移动鼠标")
        schedule(30)
    }

    private func handle(_ event: NSEvent) {
        guard running else { return }
        let origin = source.origin(of: event)
        if origin == .remote { stop(.remote); return }
        if origin == .unknown {
            if armed { stop(.remote) }
            return
        }
        if !armed {
            if event.type == .mouseMoved, event.deltaX != 0 || event.deltaY != 0,
               NSEvent.pressedMouseButtons == 0 { arm() }
            return
        }
        update(at: Safety.now, animate: false, notified: true)
    }

    /// The product reaches this path only on a recent, local movement.
    /// The separately built QA host calls it on an idle, guarded test board.
    func arm() {
        guard running, !armed else { return }
        let now = Safety.now
        let point = NSEvent.mouseLocation
        guard let current = ScreenGeometry.current(at: point) else { stop(.surface); return }
        if let failure = EnvironmentCheck.check() { stop(failure); return }
        armed = true
        screen = current
        firstFrame = now
        presentation = BallPresentation(input: sample(at: point), bounds: current.work, size: size, at: now,
                                        scale: current.scale, ball: ball, ballPanel: ballPanel, dogPanel: dogPanel)
        update(at: now, animate: true)
        guard running else { return }
        dogPanel.orderFrontRegardless()
        ballPanel.orderFrontRegardless()
        ballPanel.displayIfNeeded()
        CATransaction.flush()
        firstFrame = Safety.now
        onStatus?("准备中")
    }

    private func schedule(_ hz: Int) {
        guard running, hz != timerHz else { return }
        timer?.invalidate()
        timerHz = hz
        let t = Timer(timeInterval: 1 / Double(hz), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.001
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func update(at now: TimeInterval, animate: Bool, notified: Bool = false) {
        let p = NSEvent.mouseLocation
        guard let screen, screen.contains(p) else { stop(.interrupted); return }
        let permitted = owner?.acknowledged == true && !reducedMotion && !lowPower
        guard let presentation, presentation.observe(sample(at: p), at: now, notified: notified, enabled: permitted)
        else { stop(.surface); return }
        let fps = presentation.scene.cadence(at: now, reducedMotion: reducedMotion, lowPower: lowPower)
        schedule(fps > 15 ? (lowPower ? 60 : 120) : 24)
        if notified && nextDogFrame - now > 1 / Double(max(1, fps)) { nextDogFrame = now }
        guard animate, fps > 0, now + 0.002 >= nextDogFrame else { return }
        nextDogFrame = now + 1 / Double(fps)
        guard let pose = presentation.advance(to: now, reducedMotion: reducedMotion, lowPower: lowPower)
        else { stop(.surface); return }
        if dogPanel.alphaValue > 0 {
            do { try dog.render(pose, scale: screen.scale) }
            catch { stop(.surface) }
        }
    }

    private func tick() {
        guard running else { return }
        let now = Safety.now
        if rescue.pressed(Safety.rescuePressed, at: now) { stop(.emergency); return }
        if let deadline, now >= deadline { stop(.ended); return }
        guard armed else {
            if now >= waitUntil { stop(.noLocalInput) }
            return
        }
        update(at: now, animate: true)
        guard running else { return }
        if let reason = owner?.reason { stop(StopReason(reason)); return }
        // Wait for a committed frame, a Metal completion, the panel's
        // occlusion state and its WindowServer entry. Never hide on launch.
        let valid = ballPanel.presentable && ball.valid(at: presentation?.scene.chase.pointer ?? .zero)
        if owner == nil {
            guard now - firstFrame < 1.25 else { stop(.surface); return }
            guard now - firstFrame >= 0.09, valid, dog.completed > 0 else { return }
        } else if !valid { stop(.surface); return }
        if now >= nextEnvironmentCheck || owner == nil {
            if let failure = EnvironmentCheck.check(ball: ballPanel) { stop(failure); return }
            reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            nextEnvironmentCheck = now + 0.22
        }
        if owner == nil {
            deadline = duration.map { now + $0 }
            do {
                owner = try GuardOwner(deadline: deadline)
            } catch {
                stop(.guardian)
                return
            }
        }
        if now >= nextPulse {
            if let issue = owner?.sendPulse() { stop(StopReason(issue)); return }
            nextPulse = now + 0.045
        }
        if owner?.acknowledged == true, now >= nextTitle {
            onStatus?(deadline.map { "\(max(1, Int(ceil($0 - now)))) 秒" } ?? "")
            nextTitle = now + 0.25
        }
    }

    func stop(_ reason: StopReason) {
        guard running, !stopping else { return }
        stopping = true
        running = false
        timer?.invalidate()
        timer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        owner?.closeLease()
        // Keep a real visual marker until the child has returned its hide.
        // No indefinite wait if the child itself has been externally stopped.
        let end = Safety.now + 0.18
        while owner?.alive == true && Safety.now < end { usleep(1_000) }
        owner?.stopIfStuck()
        ballPanel.orderOut(nil)
        dogPanel.orderOut(nil)
        onStop?(reason)
    }
}
