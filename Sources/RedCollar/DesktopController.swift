import AppKit
import RedCollarKit

/// Sleep, switching login sessions and opening the game are independent of
/// the user's pause switch. Wake notifications must never undo that choice.
struct DesktopState {
    enum Suspension: Hashable { case asleep, displayOff, inactiveSession, playing, menu }
    private(set) var interruptions = Set<Suspension>()
    var paused = false
    var playing: Bool { interruptions.contains(.playing) }
    var follows: Bool { !paused && interruptions.isEmpty }

    mutating func set(_ reason: Suspension, _ suspended: Bool) {
        if suspended { interruptions.insert(reason) }
        else { interruptions.remove(reason) }
    }
}

@MainActor final class DesktopController: NSObject, NSMenuDelegate {
    private let defaults: UserDefaults
    private let sizeKey = "DesktopDogSize"
    private var status: NSStatusItem?
    private(set) var state = DesktopState()
    private(set) var size: DesktopSize
    private(set) var menu = NSMenu()
    private var failure: String?
    private var installed = false
    let overlay: DesktopOverlay
    var openGame: (() -> Void)?
    var closeGame: (() -> Void)?

    init(artist: Artist, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        size = (defaults.object(forKey: sizeKey) as? Int).flatMap(DesktopSize.init) ?? .medium
        overlay = DesktopOverlay(artist: artist, size: size)
        super.init()
        updateMenu()
        overlay.onFailure = { [weak self] error in
            self?.failure = error.localizedDescription
            self?.state.paused = true
            self?.updateMenu()
        }
    }

    func install() {
        guard !installed else { return }
        installed = true
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateMenu()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(lifecycle(_:)), name: name, object: nil)
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.accessibilityDisplayOptionsDidChangeNotification] {
            workspace.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        for name in [NSApplication.didChangeScreenParametersNotification, .NSProcessInfoPowerStateDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        synchronize()
    }

    func shutdown() {
        installed = false
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        overlay.stop()
        if let status { NSStatusBar.system.removeStatusItem(status) }
        status = nil
    }

    @objc private func refresh() { overlay.refreshScreens() }

    @objc private func lifecycle(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: state.set(.asleep, true)
        case NSWorkspace.didWakeNotification: state.set(.asleep, false)
        case NSWorkspace.screensDidSleepNotification: state.set(.displayOff, true)
        case NSWorkspace.screensDidWakeNotification: state.set(.displayOff, false)
        case NSWorkspace.sessionDidResignActiveNotification: state.set(.inactiveSession, true)
        case NSWorkspace.sessionDidBecomeActiveNotification: state.set(.inactiveSession, false)
        default: return
        }
        synchronize()
    }

    private func synchronize() {
        if installed && state.follows { overlay.start(size: size) }
        else { overlay.stop() }
    }

    private func updateMenu() {
        let next = NSMenu(title: "Doudou Cursor")
        next.delegate = self
        next.autoenablesItems = false
        func item(_ title: String, _ action: Selector, icon: String) -> NSMenuItem {
            let entry = next.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            return entry
        }
        let symbol = state.paused ? "pause.circle.fill" : "pawprint.fill"
        let label = state.paused ? "Doudou Cursor · 已暂停" : "Doudou Cursor"
        status?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        status?.button?.toolTip = label
        status?.button?.setAccessibilityLabel(label)
        if let failure {
            let error = next.addItem(withTitle: "暂时无法绘制豆豆", action: nil, keyEquivalent: "")
            error.isEnabled = false
            error.toolTip = failure
        }
        if !state.playing {
            _ = item(state.paused ? "恢复桌面跟随" : "暂停桌面跟随",
                     #selector(togglePause), icon: state.paused ? "play.fill" : "pause.fill")
            let choices = NSMenu(title: "豆豆大小")
            for (value, label) in zip(DesktopSize.allCases, ["小", "中", "大"]) {
                let option = choices.addItem(withTitle: label, action: #selector(resize(_:)), keyEquivalent: "")
                option.target = self
                option.tag = value.rawValue
                option.state = size == value ? .on : .off
            }
            let group = next.addItem(withTitle: choices.title, action: nil, keyEquivalent: "")
            group.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)
            group.submenu = choices
            next.addItem(.separator())
        }
        _ = item(state.playing ? "关闭玩耍窗口" : "打开玩耍窗口", #selector(toggleGame), icon: "tennisball")
        next.addItem(.separator())
        _ = item("退出 Doudou Cursor", #selector(quit), icon: "power")
        menu = next
        status?.menu = next
    }

    // Also reachable by reopening the application if the notch or a crowded
    // menu bar has pushed the paw icon out of view.
    func showMenu() {
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        state.set(.menu, true)
        synchronize()
    }

    func menuDidClose(_ menu: NSMenu) {
        state.set(.menu, false)
        // Dispatch after the selected action so opening the game or pausing
        // never flashes the desktop dog behind the menu.
        DispatchQueue.main.async { [weak self] in self?.synchronize() }
    }

    @objc private func togglePause() {
        failure = nil
        state.paused.toggle()
        updateMenu()
        synchronize()
    }

    @objc private func resize(_ sender: NSMenuItem) {
        guard let value = DesktopSize(rawValue: sender.tag) else { return }
        size = value
        defaults.set(value.rawValue, forKey: sizeKey)
        updateMenu()
        synchronize()
    }

    @objc private func toggleGame() {
        if state.playing { closeGame?() }
        else {
            state.set(.playing, true)
            synchronize()
            updateMenu()
            openGame?()
        }
    }

    func gameClosed() {
        state.set(.playing, false)
        updateMenu()
        synchronize()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
