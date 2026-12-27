import AppKit
import RedCollarKit

struct DesktopDisplay: Equatable {
    let frame: CGRect
    let workArea: CGRect
    let scale: CGFloat

    static func at(_ point: CGPoint, in displays: [Self]) -> Self? {
        // Cocoa screen coordinates include the upper edge (y == maxY). Using
        // CGRect.contains would lose the cursor at the very top of a display.
        if let match = displays.first(where: {
            point.x >= $0.frame.minX && point.x < $0.frame.maxX &&
            point.y > $0.frame.minY && point.y <= $0.frame.maxY
        }) { return match }
        // Hot-plug, a desktop corner and a remote pointer warp can briefly
        // put the point just outside all screens. Never clamp the ball itself.
        func distance(_ display: Self) -> CGFloat {
            let r = display.frame
            return hypot(max(r.minX - point.x, 0, point.x - r.maxX),
                         max(r.minY - point.y, 0, point.y - r.maxY))
        }
        return displays.min { distance($0) < distance($1) }
    }
}

extension DesktopInput {
    static func current() -> Self {
        func count(_ type: CGEventType) -> UInt32 {
            CGEventSource.counterForEventType(.combinedSessionState, eventType: type)
        }
        let mask = NSEvent.pressedMouseButtons
        return Self(point: NSEvent.mouseLocation, held: mask & 1 != 0,
                    leftPressCount: count(.leftMouseDown), otherHeld: mask & ~1 != 0,
                    otherPressCount: count(.rightMouseDown) &+ count(.otherMouseDown),
                    movementCount: count(.mouseMoved))
    }
}

/// Owns only the two tiny panels. AppKit's asynchronous global mouse monitor
/// wakes them immediately. A timer reconciles coalesced, missed or remote
/// movement even when the OS delivers no monitor callback.
@MainActor final class DesktopOverlay {
    let dog: DesktopDogView
    let marker = TennisMarker()
    let dogPanel: DesktopPanel
    let ballPanel: DesktopPanel
    private var displays: [DesktopDisplay] = []
    private var display: DesktopDisplay?
    private var scene: DesktopScene?
    var chase: DesktopChase? { scene?.chase }
    private var monitor: Any?
    private var timer: Timer?
    private var timerHz = 0
    private var reducedMotion = false
    private var lowPower = false
    private var size: DesktopSize
    private let readInput: () -> DesktopInput
    private var lastMarkerOpacity: Float = 0
    // A host drawing an independent system-ball cursor must veto borrowing it.
    var allowsBallPlay = true
    private(set) var running = false
    var onFailure: ((Error) -> Void)?

    init(artist: Artist, size: DesktopSize, readInput: @escaping () -> DesktopInput = DesktopInput.current) {
        self.size = size
        self.readInput = readInput
        dog = DesktopDogView(artist: artist, side: size.canvasSide)
        dogPanel = DesktopPanel(view: dog)
        ballPanel = DesktopPanel(view: marker)
    }

    func start(size: DesktopSize) {
        if running && self.size == size { return }
        stop()
        self.size = size
        dogPanel.setContentSize(CGSize(width: size.canvasSide, height: size.canvasSide))
        running = true
        // No keyboard, modifiers, scroll, event tap or local event filter.
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                       .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                       .otherMouseDown, .otherMouseUp]
        ) { [weak self] _ in
            self?.sample(at: CACurrentMediaTime(), draw: false, notified: true)
        }
        refreshScreens()
    }

    func stop() {
        running = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        timer?.invalidate()
        timer = nil
        timerHz = 0
        ballPanel.orderOut(nil)
        dogPanel.orderOut(nil)
        display = nil
        scene = nil
    }

    func refreshScreens() {
        guard running else { return }
        displays = NSScreen.screens.map {
            DesktopDisplay(frame: $0.frame, workArea: $0.visibleFrame, scale: $0.backingScaleFactor)
        }
        reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        display = nil
        if displays.isEmpty {
            ballPanel.orderOut(nil)
            dogPanel.orderOut(nil)
            timer?.invalidate()
            timer = nil
            timerHz = 0
            return
        }
        sample(at: CACurrentMediaTime(), draw: true)
    }

    private func schedule(_ hz: Int) {
        guard timerHz != hz else { return }
        timer?.invalidate()
        timerHz = hz
        let next = Timer(timeInterval: 1 / Double(hz), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sample(at: CACurrentMediaTime(), draw: true)
            }
        }
        next.tolerance = hz > 15 ? 0.001 : 0.006
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func sample(at now: TimeInterval, draw: Bool, notified: Bool = false) {
        guard running else { return }
        let current = readInput()
        let point = current.point
        guard let screen = DesktopDisplay.at(point, in: displays) else { return }
        let switched = screen != display
        if switched {
            display = screen
            if let center = scene?.center {
                let occupied = displays.first { $0.frame.contains(center) }
                scene?.changeDisplay(to: screen.workArea, occupied: occupied?.workArea, at: now)
            } else {
                scene = DesktopScene(input: current, bounds: screen.workArea, size: size, at: now)
            }
        }
        let allowed = allowsBallPlay && !reducedMotion && !lowPower
        let changed = scene?.observe(current, at: now, notified: notified, enabled: allowed) == true
        guard let state = chase else { return }
        let opacity = state.markerOpacity(at: now)
        if switched || changed || opacity != lastMarkerOpacity {
            marker.place(at: point, in: ballPanel, backingScale: screen.scale, opacity: opacity, toy: scene?.toy)
            lastMarkerOpacity = opacity
            // Even a click wholly between draws restores the only green
            // marker and fades an obscuring dog before the next Metal frame.
            if state.opacity < dogPanel.alphaValue { dogPanel.alphaValue = state.opacity }
        }
        let hz = scene?.cadence(at: now, reducedMotion: reducedMotion, lowPower: lowPower) ?? 0
        schedule(hz == 0 ? (monitor == nil ? 30 : 8) : hz)
        guard switched || (draw && hz > 0),
              let frame = scene?.advance(to: now, reducedMotion: reducedMotion, lowPower: lowPower),
              let next = scene else { return }
        if next.toy != nil || marker.showingToy {
            marker.place(at: point, in: ballPanel, backingScale: screen.scale, opacity: opacity, toy: next.toy)
        }
        dogPanel.move(center: next.center)
        let panelCenter = CGPoint(x: dogPanel.frame.midX, y: dogPanel.frame.midY)
        let pose = next.aligned(frame, panelCenter: panelCenter)
        let alpha = next.chase.opacity
        if dogPanel.alphaValue != alpha { dogPanel.alphaValue = alpha }
        if switched {
            dogPanel.orderFrontRegardless()
            ballPanel.orderFrontRegardless()
        }
        guard alpha > 0 else { return }
        do {
            let dogScale = DesktopDisplay.at(next.center, in: displays)?.scale ?? screen.scale
            try dog.render(pose, backingScale: dogScale)
        } catch {
            stop()
            onFailure?(error)
        }
    }
}
