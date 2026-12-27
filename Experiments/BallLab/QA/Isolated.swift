// Built separately by QA/build.sh. Never a source of the shipped executable.
import AppKit
import BallSafety
import QuartzCore
import RedCollarKit

func tell(_ value: String) { FileHandle.standardOutput.write(Data((value + "\n").utf8)) }

@main @MainActor final class Isolated: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let owner = Isolated()
        app.setActivationPolicy(.accessory)
        app.delegate = owner
        withExtendedLifetime(owner) { app.run() }
    }

    var panel: FloatingSurface?
    var strip: FloatingSurface?
    var session: BallSession?
    var proof: SurfaceProof?
    var lock: InstanceLock?
    var timer: Timer?
    var deadline = Safety.now + 70
    var capture: RealCapture?
    var ready = false
    var ending = false
    var initial = NSEvent.mouseLocation
    let originalFront = NSWorkspace.shared.frontmostApplication?.processIdentifier
    var companionPID: pid_t = -1
    var boardNumber = 0
    var captureRect = CGRect.zero
    var board = false
    var reported = false
    var lastHit = 0

    func safe() -> Bool {
        let any = CGEventType(rawValue: .max)!
        let clear = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) > 20
            && CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any) > 20
        return clear && Safety.now < deadline && NSEvent.pressedMouseButtons == 0
            && NSEvent.mouseLocation == initial && !NSApp.isActive && !Safety.rescuePressed
            && originalFront != nil && originalFront == NSWorkspace.shared.frontmostApplication?.processIdentifier
            && Safety.consoleReady() && NSScreen.screens.count == 1 && NSScreen.screens[0].backingScaleFactor == 1
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        guard args.count >= 2, safe(), EnvironmentCheck.check() == nil else { abortTest("not idle, not safe or conflict"); return }
        _ = fcntl(STDIN_FILENO, F_SETFL, O_NONBLOCK)
        board = args[1] == "board"
        if board {
            guard args.count == 4, let pid = pid_t(args[2]), CGPreflightScreenCaptureAccess() else {
                abortTest("board recording preflight"); return
            }
            companionPID = pid
            makeBoard()
            deadline = Safety.now + 32
            let streams = RealCapture(captureRect, directory: args[3])
            capture = streams
            Task {
                do {
                    try await streams.start(host: pid)
                    guard safe(), !ending else { abortTest("unsafe after warm-up"); return }
                    panel?.orderFrontRegardless()
                    panel?.displayIfNeeded()
                    strip?.orderFrontRegardless()
                    strip?.displayIfNeeded()
                    CATransaction.flush()
                    deadline = Safety.now + 5
                    tell("BOARDLIVE")
                }
                catch { abortTest("stream failed \(error)") }
            }
        } else {
            lock = InstanceLock()
            guard lock != nil, let renderer = try? Artist(model: .tennis, desktopOnly: true) else {
                abortTest("renderer or lock"); return
            }
            let overlay = BallSession(artist: renderer, size: .large, duration: 1.0)
            session = overlay
            deadline = Safety.now + 52
            overlay.onStop = { [weak self, weak overlay] reason in
                let result = overlay?.owner?.reason
                tell("STOP \(reason) helper=\(String(describing: result)) safe=\(self?.safe() ?? false)")
            }
            tell("READY \(getpid())")
        }
        let poll = Timer(timeInterval: 0.009, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
    }

    func makeBoard() {
        let screen = NSScreen.screens[0]
        let frame = screen.frame
        let w: CGFloat = 330
        let h: CGFloat = 204
        // Current physical pointer only. Never move it for the sake of a shot.
        let center = DesktopChase(pointer: initial, bounds: screen.visibleFrame, size: .large, at: 0).center
        let x = min(frame.maxX - w, max(0, floor((initial.x + center.x - w) * 0.5)))
        let y = min(frame.maxY - h, max(0, floor((initial.y + center.y - h) * 0.5)))
        let rect = CGRect(x: x, y: y, width: w, height: h)
        let onMenu = initial.y > screen.visibleFrame.maxY - 16
        let level = NSWindow.Level.mainMenu.rawValue - 2
        let view = NSView(frame: .init(origin: .zero, size: rect.size))
        let surface = FloatingSurface(view: view, level: level)
        surface.backgroundColor = .white
        surface.isOpaque = true
        surface.setFrame(rect, display: true)
        if onMenu {
            // Cover the menu strip while leaving the companion visible below.
            let inset = max(36, frame.maxY - screen.visibleFrame.maxY + 3)
            let band = CGRect(x: rect.minX, y: frame.maxY - inset, width: w, height: inset)
            let cover = FloatingSurface(view: NSView(frame: CGRect(origin: .zero, size: band.size)),
                                        level: NSWindow.Level.popUpMenu.rawValue + 2)
            cover.backgroundColor = .white
            cover.isOpaque = true
            cover.setFrame(band, display: true)
            strip = cover
        }
        panel = surface
        boardNumber = surface.windowNumber
        let topY = frame.maxY - rect.maxY
        let trim = onMenu ? 0 : max(0, screen.frame.maxY - screen.visibleFrame.maxY + 2 - topY)
        captureRect = CGRect(x: x, y: topY + trim, width: w, height: h - trim)
        tell("BOARD \(getpid()) \(boardNumber) \(Int(captureRect.minX)),\(Int(captureRect.minY)),\(Int(w)),\(Int(captureRect.height)) \(initial.x-x) \(frame.maxY-initial.y-captureRect.minY)")
    }

    // Independent guard on each capture. Refuse any intersecting window other
    // than the two controlled processes, real cursor, and the display filter.
    func unobstructed() -> Bool {
        guard let panel, panel.presentable, panel.isOpaque,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                    as? [[String: Any]] else { return false }
        for row in rows {
            if row[kCGWindowNumber as String] as? Int == boardNumber { return true }
            let pid = row[kCGWindowOwnerPID as String] as? pid_t ?? -1
            if pid == companionPID || pid == getpid() { continue }
            let level = row[kCGWindowLayer as String] as? Int
            let owner = row[kCGWindowOwnerName as String] as? String
            if owner == "Window Server", level == Int(CGWindowLevelForKey(.cursorWindow)) { continue }
            if owner == "MonitorControl", level == Int(CGShieldingWindowLevel()),
               NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "app.monitorcontrol.MonitorControl" { continue }
            guard let dict = row[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: dict as CFDictionary) else { return false }
            if bounds.intersects(captureRect) {
                let part = bounds.intersection(captureRect)
                if let strip, strip.presentable, part.maxY <= strip.frame.height,
                   (level ?? Int.max) < strip.level.rawValue { continue }
                return false
            }
        }
        return false
    }

    func step() {
        guard safe() else { abortTest("activity, timeout or login change"); return }
        var command: UInt8 = 0
        let n = read(STDIN_FILENO, &command, 1)
        if n == 0 || command == 113 { finish(); return }
        if board {
            if !ready && capture?.ready == true && panel?.presentable == true {
                ready = true
                tell("STREAMS 2 apps only, 2 streams, system cursor on/off, no audio")
            }
            capture?.detectStage()
            if let label = [UInt8(98): "before", 100: "during", 101: "after", 119: "while-stalled", 114: "returned"][command] {
                guard unobstructed(), EnvironmentCheck.check() == nil else { abortTest("untrusted window"); return }
                do { try capture?.snapshot(label) }
                catch { abortTest("pair invalid \(error)") }
            }
            return
        }
        guard let session else { return }
        if command == 109 {
            guard !session.running, proof == nil, safe(), let screen = NSScreen.screens.first,
                  let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], 0) as? [[String: Any]],
                  let board = rows.compactMap({ row -> CGRect? in
                      guard let pid = row[kCGWindowOwnerPID as String] as? pid_t,
                            NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "local.dogcursor.balllab.WhiteBoard",
                            let info = row[kCGWindowBounds as String] as? [String: Any],
                            let rect = CGRect(dictionaryRepresentation: info as CFDictionary),
                            rect.width == 330, rect.height == 204,
                            rect.contains(CGPoint(x: initial.x, y: screen.frame.maxY - initial.y)) else { return nil }
                      return rect
                  }).first else { abortTest("no controlled board"); return }
            do {
                proof = try SurfaceProof(session: session, screen: screen, board: board)
                deadline = Safety.now + 1.8
                try proof?.stage(safe: safe)
            } catch { abortTest("unable to show contained panels"); return }
        }
        if let proof {
            do {
                try proof.report()
                if command == 114 { try proof.interrupt() }
            } catch { abortTest("invalid surface"); return }
            return
        }
        if command == 97 {
            guard safe(), let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], 0) as? [[String: Any]],
                  rows.contains(where: { row in
                      guard let pid = row[kCGWindowOwnerPID as String] as? pid_t,
                            NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "local.dogcursor.balllab.WhiteBoard",
                            let info = row[kCGWindowBounds as String] as? [String: Any],
                            let bounds = CGRect(dictionaryRepresentation: info as CFDictionary)
                      else { return false }
                      return bounds.contains(CGPoint(x: initial.x, y: NSScreen.screens[0].frame.maxY - initial.y))
                  }) else { abortTest("missing verified board"); return }
            lastHit = NSWindow.windowNumber(at: initial, belowWindowWithWindowNumber: 0)
            session.begin()
            session.arm()
            tell("STAGED ball=\(session.ballPanel.windowNumber) dog=\(session.dogPanel.windowNumber)")
        }
        if command == 115 { session.stop(.user) }
        if !reported, let guardOwner = session.owner, guardOwner.acknowledged {
            let unchanged = lastHit == NSWindow.windowNumber(at: initial, belowWindowWithWindowNumber: 0)
            let pass = session.ballPanel.ignoresMouseEvents && session.dogPanel.ignoresMouseEvents
                && !session.ballPanel.canBecomeKey && !session.dogPanel.canBecomeKey
            let centered = session.ball.valid(at: initial)
            let solid = session.ballPanel.presentable
            tell("LIVE \(guardOwner.pid) centered=\(centered) passThrough=\(pass) sameHit=\(unchanged) active=\(NSApp.isActive) visible=\(solid) dogFrames=\(session.dog.completed)")
            reported = true
        }
    }

    func abortTest(_ reason: String) { tell("ABORT \(reason)"); finish() }
    func finish() {
        guard !ending else { return }
        ending = true
        proof?.close()
        session?.stop(.user)
        timer?.invalidate()
        panel?.orderOut(nil)
        strip?.orderOut(nil)
        tell("END unchanged=\(initial == NSEvent.mouseLocation) front=\(originalFront == NSWorkspace.shared.frontmostApplication?.processIdentifier)")
        if let capture {
            Task { await capture.stop(); NSApp.terminate(nil) }
        } else { NSApp.terminate(nil) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        session?.stop(.interrupted)
        panel?.orderOut(nil)
        strip?.orderOut(nil)
    }
}
