// No PointerGuard, no session, no event generation. A known control window
// in a separate process is the hit target at each point before/after show.
import AppKit
import RedCollarKit
import QuartzCore

@main @MainActor final class TargetProbe: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = TargetProbe()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    let boardID = "local.dogcursor.balllab.Controls"
    let ball = BallView()
    var panel: FloatingSurface!
    var dog: CompanionView!
    var dogPanel: FloatingSurface!
    let initial = NSEvent.mouseLocation
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    var target = 0
    var started = 0.0
    var timer: Timer?
    var points = [CGPoint]()
    var selected = 0
    var cpu = [Double]()
    var ticks = 0
    var exact = 0
    var lastTick = 0.0
    var model: DesktopChase!
    let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("BallLab-Probe-7892.log")

    func log(_ note: String) {
        let file = try? FileHandle(forWritingTo: logURL)
        _ = try? file?.seekToEnd()
        try? file?.write(contentsOf: Data((note + "\n").utf8))
        try? file?.close()
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let board = NSRunningApplication.runningApplications(withBundleIdentifier: boardID).first,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], 0) as? [[String: Any]],
              let row = rows.first(where: { $0[kCGWindowOwnerPID as String] as? pid_t == board.processIdentifier
                && $0[kCGWindowLayer as String] as? Int == NSWindow.Level.floating.rawValue }),
              let id = row[kCGWindowNumber as String] as? Int,
              let bounds = row[kCGWindowBounds as String] as? [String: Any],
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
              let screen = NSScreen.screens.first, !NSApp.isActive,
              let renderer = try? Artist(model: .tennis, desktopOnly: true)
        else { log("FAIL no isolated controls"); NSApp.terminate(nil); return }
        target = id
        let x = frame.minX
        let y = screen.frame.maxY - frame.maxY
        points = [(489,292), (72,226), (181,226), (200,80), (504,80), (285,165)].map {
            CGPoint(x: x + CGFloat($0.0), y: y + CGFloat($0.1))
        }
        guard points.allSatisfy(hit), NSEvent.mouseLocation == initial else {
            log("FAIL existing hit target"); NSApp.terminate(nil); return
        }
        let size = DesktopSize.medium
        panel = FloatingSurface(view: ball, level: NSWindow.Level.popUpMenu.rawValue + 8)
        dog = CompanionView(artist: renderer, side: size.canvasSide)
        dogPanel = FloatingSurface(view: dog, level: NSWindow.Level.mainMenu.rawValue - 1)
        started = CACurrentMediaTime()
        model = DesktopChase(pointer: points[0], bounds: screen.visibleFrame, size: size, at: started)
        log("before target=\(target) originalHits=\(points.filter(hit).count)/\(points.count) host=\(getpid()) board=\(board.processIdentifier)")
        dogPanel.orderFrontRegardless()
        panel.orderFrontRegardless()
        let poll = Timer(timeInterval: 1/90, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
    }
    func hit(_ point: CGPoint) -> Bool { NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == target }
    func tick() {
        let now = CACurrentMediaTime()
        let elapsed = now - started
        guard elapsed < 80, NSEvent.mouseLocation == initial, NSEvent.pressedMouseButtons == 0,
              !NSApp.isActive, NSWorkspace.shared.frontmostApplication?.processIdentifier == front,
              NSRunningApplication.runningApplications(withBundleIdentifier: boardID).count == 1
        else { NSApp.terminate(nil); return }
        if elapsed > 2, now - lastTick < 0.20 { return }
        lastTick = now
        // Traverse only the controlled surface, without changing the real pointer.
        let t = min(1, elapsed / 1.8) * Double(points.count)
        let index = Int(t) % points.count
        let a = points[index]
        let b = points[(index + 1) % points.count]
        let u = CGFloat(t - floor(t))
        let p = CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
        let begin = CACurrentMediaTime()
        let placed = ball.place(p, on: panel, scale: panel.backingScaleFactor, precision: index == 1 || index == 3)
        cpu.append((CACurrentMediaTime() - begin) * 1000)
        model.observe(p, leftDown: index == 1 || index == 3, at: now)
        model.advance(to: now)
        dogPanel.move(to: model.center)
        dogPanel.alphaValue = model.opacity
        if elapsed < 4 { try? dog.render(model.frame(at: now), scale: dogPanel.backingScaleFactor) }
        let pass = placed && ball.valid(at: p) && panel.ignoresMouseEvents && dogPanel.ignoresMouseEvents
            && !panel.canBecomeKey && !dogPanel.canBecomeKey && hit(p) && points.allSatisfy(hit)
        if pass { exact += 1 }
        ticks += 1
        guard pass else { log("FAIL hit changed or placement"); NSApp.terminate(nil); return }
        if elapsed > 2 && selected == 0 {
            selected = 1
            log("checked=\(exact)/\(ticks) hits=\(points.filter(hit).count)/\(points.count) target=\(target) pass=\(pass) ball=\(panel.windowNumber) dog=\(dogPanel.windowNumber) GPUframes=\(dog.completed) p95PlaceMS=\(cpu.sorted()[cpu.count * 95 / 100])")
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        log("END checked=\(exact)/\(ticks) sameForeground=\(front == NSWorkspace.shared.frontmostApplication?.processIdentifier) sameMouse=\(initial == NSEvent.mouseLocation)")
        timer?.invalidate()
        dogPanel?.orderOut(nil)
        panel?.orderOut(nil)
    }
}
