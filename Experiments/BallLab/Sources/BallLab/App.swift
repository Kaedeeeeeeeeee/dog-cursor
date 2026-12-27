import AppKit
import BallSafety
import RedCollarKit

@main @MainActor final class LabApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static func main() {
        guard let lock = InstanceLock() else { return }
        let app = NSApplication.shared
        let delegate = LabApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime((lock, delegate)) { app.run() }
    }

    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var artist: Artist?
    private var session: BallSession?
    private var message = StopReason.user.message
    private var showingHelp = false
    private var lastLabel: String?
    private var size = DesktopSize.medium
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let raw = UserDefaults.standard.object(forKey: "DogSize") as? Int,
           let choice = DesktopSize(rawValue: raw) { size = choice }
        menu.autoenablesItems = false
        menu.delegate = self
        status.menu = menu
        refreshStatus()
        observeChanges()

        // Smoke-checking a freshly extracted release must never hide a cursor.
        if CommandLine.arguments.contains("--check-bundle") {
            do {
                let renderer = try Artist(model: .tennis, desktopOnly: true)
                let overlay = BallSession(artist: renderer, size: size, duration: Safety.trial)
                guard overlay.ballPanel.ignoresMouseEvents, overlay.dogPanel.ignoresMouseEvents,
                      !overlay.ballPanel.canBecomeKey, !overlay.dogPanel.canBecomeKey,
                      overlay.owner == nil, !overlay.running,
                      FileManager.default.isExecutableFile(atPath:
                        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/PointerGuard").path),
                      BallView.raster(scale: 1, precision: false) != nil,
                      BallView.raster(scale: 2, precision: true) != nil else { exit(3) }
                print("BallLab bundle ready; Metal and both ball scales loaded; passThrough=true; no lease")
                NSApp.terminate(nil)
            } catch { exit(2) }
            return
        }
        DispatchQueue.main.async { [weak self] in self?.help() }
    }

    private func observeChanges() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.willPowerOffNotification] {
            workspace.addObserver(self, selector: #selector(interruption), name: name, object: nil)
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(checkApp(_:)), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(interruption),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked",
                     "com.apple.screensaver.didstart", "com.apple.screensaver.didstop"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(interruption),
                name: NSNotification.Name(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in self?.quit() }
            source.resume()
            signals.append(source)
        }
    }

    @objc private func interruption() { session?.stop(.interrupted) }

    @objc private func checkApp(_ note: Notification) {
        guard let session else { return }
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           EnvironmentCheck.editions.contains(app.bundleIdentifier ?? "") {
            session.stop(.otherEdition)
        } else if let reason = EnvironmentCheck.unsafeForeground {
            session.stop(reason)
        }
    }

    private func refreshStatus(_ text: String = "") {
        guard let button = status.button else { return }
        let live = session != nil
        let title = "豆豆网球 · " + (live ? "按住 ⌃⌥⌘ 恢复系统指针" : message)
        guard lastLabel != title + text else { return }
        lastLabel = title + text
        button.image = NSImage(systemSymbolName: live ? "tennisball.fill" : "tennisball",
                               accessibilityDescription: title)
            ?? NSImage(systemSymbolName: "pawprint", accessibilityDescription: title)
        button.imagePosition = text.isEmpty ? .imageOnly : .imageLeading
        button.title = text
        button.toolTip = title
        button.setAccessibilityLabel(title)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ title: String, _ action: Selector?, _ symbol: String? = nil, _ key: String = "") {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            entry.isEnabled = action != nil
            if let symbol { entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        }
        if session != nil {
            item("暂停并恢复系统指针", #selector(pause), "pause.circle", "p")
            item("紧急恢复　按住 ⌃⌥⌘ 半秒", nil)
        } else {
            item(message, nil)
            item("试用 15 秒", #selector(trial), "timer", "t")
            item("持续开启", #selector(continuous), "play.circle", "r")
        }
        menu.addItem(.separator())
        let group = menu.addItem(withTitle: "豆豆大小", action: nil, keyEquivalent: "")
        group.image = NSImage(systemSymbolName: "pawprint", accessibilityDescription: nil)
        group.isEnabled = session == nil
        group.toolTip = session == nil ? nil : "请先暂停，再调整豆豆大小"
        let options = NSMenu(title: "豆豆大小")
        for (s, name) in zip(DesktopSize.allCases, ["小", "中", "大"]) {
            let entry = options.addItem(withTitle: name, action: #selector(resize(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = s.rawValue
            entry.state = s == size ? .on : .off
        }
        group.submenu = options
        item("使用说明与紧急恢复", #selector(help), "questionmark.circle", "?")
        menu.addItem(.separator())
        item("退出豆豆网球", #selector(quit), "power", "q")
    }

    @objc private func resize(_ entry: NSMenuItem) {
        guard session == nil, let selected = DesktopSize(rawValue: entry.tag) else { return }
        size = selected
        UserDefaults.standard.set(selected.rawValue, forKey: "DogSize")
    }

    @objc private func help() {
        guard !showingHelp else { return }
        pause()
        showingHelp = true
        defer { showingHelp = false }
        let alert = NSAlert()
        alert.messageText = "豆豆网球 · 实验版"
        alert.informativeText = """
        选择试用后，请在 8 秒内移动本机鼠标。系统指针会暂时隐藏，球心就是点击位置。

        豆豆叼起球时，黑白准星标出点击位置。移动、点击或滚动，球立即归位。

        按住 Control + Option + Command 半秒，随时恢复系统指针。

        试用 15 秒后自动恢复。点菜单栏的网球可持续开启、暂停或退出。请勿在远控中开启。
        """
        alert.addButton(withTitle: "试用 15 秒")
        alert.addButton(withTitle: "保持暂停").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "退出")
        NSApp.activate()
        let result = alert.runModal()
        if result == .alertFirstButtonReturn { trial() }
        if result == .alertThirdButtonReturn { quit() }
    }

    @objc private func trial() { start(duration: Safety.trial) }
    @objc private func continuous() { start(duration: nil) }

    private func start(duration: TimeInterval?) {
        guard session == nil else { return }
        if let failure = EnvironmentCheck.check() { showFailure(failure); return }
        if artist == nil { artist = try? Artist(model: .tennis, desktopOnly: true) }
        guard let artist else { showFailure(.surface); return }
        let overlay = BallSession(artist: artist, size: size, duration: duration)
        overlay.onStatus = { [weak self] label in self?.refreshStatus(label) }
        overlay.onStop = { [weak self] reason in
            self?.session = nil
            self?.message = reason.message
            self?.refreshStatus()
        }
        session = overlay
        refreshStatus("移动鼠标")
        if NSApp.isActive { NSApp.deactivate() }
        overlay.begin()
    }

    private func showFailure(_ failure: StopReason) {
        message = failure.message
        refreshStatus()
        let alert = NSAlert()
        alert.messageText = failure.message
        alert.informativeText = "系统指针已保留。准备好后，点菜单栏的网球重试。"
        alert.addButton(withTitle: "好")
        NSApp.activate()
        alert.runModal()
    }

    @objc private func pause() { session?.stop(.user) }
    @objc private func quit() { pause(); NSApp.terminate(nil) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        pause()
        help()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        pause()
        for source in signals { source.cancel() }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        NSStatusBar.system.removeStatusItem(status)
    }
}
