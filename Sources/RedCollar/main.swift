import AppKit
import RedCollarKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow!
    private var content: WindowContent!
    private var desktop: DesktopController?
    let startsOnDesktop = usesDesktop(bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments)
    static func usesDesktop(bundleID: String?, arguments: [String]) -> Bool {
        bundleID == "com.kaede.doudoucursor" || bundleID == "local.dogcursor.DoudouCursor" || arguments.contains("--desktop")
    }
    private let inspect = CommandLine.arguments.contains("--inspection")
    private let model = launchModel(bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments)
    static func launchModel(bundleID: String?, arguments: [String]) -> PortraitModel {
        if usesDesktop(bundleID: bundleID, arguments: arguments) || bundleID == "local.dogcursor.DoudouPlay" || arguments.contains("--tennis") {
            return .tennis
        }
        if bundleID == "local.dogcursor.Doudou" || arguments.contains("--doudou") { return .doudou }
        return .redCollar
    }
    private var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? model.displayName
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let renderer = try Artist(model:model, desktopOnly:startsOnDesktop)
            if startsOnDesktop {
                let controls = DesktopController(artist: renderer)
                desktop = controls
                controls.openGame = { [weak self] in
                    guard let self else { return }
                    do {
                        let full = try Artist(model: model)
                        NSApp.setActivationPolicy(.regular)
                        showGame(full)
                    } catch {
                        desktop?.gameClosed()
                        NSAlert(error: error).runModal()
                    }
                }
                controls.closeGame = { [weak self] in self?.window?.performClose(nil) }
                if inspect {
                    controls.overlay.dog.onFrame = { [weak controls] duration in
                        guard let overlay = controls?.overlay, overlay.dog.onFrame != nil else { return }
                        overlay.dog.onFrame = nil
                        let panels = [overlay.dogPanel, overlay.ballPanel]
                        let pass = panels.allSatisfy {
                            $0.isVisible && $0.ignoresMouseEvents && !$0.canBecomeKey && !$0.canBecomeMain
                        }
                        let centered = overlay.chase?.pointer == overlay.marker.hotSpot
                        let result = "Desktop Metal frame completed on \(renderer.device.name), \(duration*1000) ms, passThrough=\(pass), centered=\(centered), active=\(NSApp.isActive)\n"
                        FileHandle.standardOutput.write(Data(result.utf8))
                        NSApp.terminate(nil)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 12) { NSApp.terminate(nil) }
                }
                controls.install()
            } else {
                showGame(renderer)
            }
        } catch {
            if inspect { FileHandle.standardError.write(Data("\(error)\n".utf8)) }
            else {
                let alert = NSAlert(error:error)
                alert.messageText = "无法打开三维预览"
                alert.informativeText = String(describing:error)
                alert.runModal()
            }
            NSApp.terminate(nil)
        }
    }
    private func showGame(_ renderer: Artist) {
        content = WindowContent(renderer)
        let w = NSWindow(contentRect:content.frame,styleMask:[.titled,.resizable,.closable,.miniaturizable,.fullSizeContentView],
                         backing:.buffered,defer:false)
        window = w
        w.title = name
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.titlebarSeparatorStyle = .none
        w.isReleasedWhenClosed = false
        w.contentMinSize = NSSize(width:604,height:436)
        w.collectionBehavior.insert(.fullScreenPrimary)
        w.acceptsMouseMovedEvents = true
        w.contentView = content
        w.delegate = self
        w.center()
        if !inspect { w.setFrameAutosaveName(model == .tennis ? "DoudouPlayWindow" : (model.isDoudou ? "DoudouWindow" : "RedCollarWindow")) }
        menus()
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(content.canvas)
        if inspect {
            // A successful launch requires a completed drawable, even if
            // the session is covered or the display link is suspended.
            content.canvas.onFrame = { [weak self] duration in
                guard let v = self?.content.canvas, v.onFrame != nil else { return }
                v.onFrame = nil
                let msg = "\(renderer.model.displayName) Metal frame completed on \(renderer.device.name), \(v.drawableSize), \(duration*1000) ms, model=\(renderer.model.rawValue)\n"
                FileHandle.standardOutput.write(Data(msg.utf8))
                NSApp.terminate(nil)
            }
            content.layoutSubtreeIfNeeded()
            DispatchQueue.main.async { [weak self] in self?.content.canvas.draw() }
            DispatchQueue.main.asyncAfter(deadline:.now()+12) { NSApp.terminate(nil) }
        } else {
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { content.canvas.perform(.pause) }
            NSApp.activate(ignoringOtherApps:true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !startsOnDesktop }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let desktop else { return true }
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else { desktop.showMenu() }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        guard let desktop, let closing = notification.object as? NSWindow, closing === window else { return }
        content.canvas.isPaused = true
        closing.delegate = nil
        closing.contentView = nil
        content = nil
        window = nil
        NSApp.windowsMenu = nil
        NSApp.helpMenu = nil
        NSApp.mainMenu = nil
        NSApp.setActivationPolicy(.accessory)
        desktop.gameClosed()
    }

    func applicationWillTerminate(_ notification: Notification) {
        desktop?.shutdown()
    }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let canvas=content?.canvas else { return }
        canvas.isPaused = canvas.session.paused || !window.occlusionState.contains(.visible)
    }
    func windowDidChangeBackingProperties(_ notification: Notification) { content?.canvas.refresh() }
    @objc private func performCommand(_ item: NSMenuItem) {
        guard let command = Command(rawValue:item.tag) else { return }
        content?.canvas.perform(command)
    }
    @objc private func help() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "\(name) · 操作说明"
        let paw = model.isDoudou ? "　6 握手" : ""
        let click = model.isDoudou ? "坐姿下点击，豆豆会伸出右前爪。" : ""
        let tennis = model == .tennis
        if tennis {
            alert.informativeText = """
            在画面里移动绿色网球，豆豆会盯着球追。轻点让他扑球，把球拨开。按住拖动，沿虚线瞄准，松手抛出。他会跑去捡球，再叼回起点。叼球时点别处，就能改放球地点。

            M 玩网球　F 一键抛球　D 演示　R 重播
            1 光标大小　2 放大全身　3 近看并回正
            4 歪头坐姿　5 侧躺回望　6 握手
            空格 暂停或继续　← → 逐帧或旋转

            近看时拖动旋转，滚动或捏合缩放。点正脸看他歪头，点坐姿再握一次手。移出活动区可取消瞄准，光标恢复原样。
            """
            alert.beginSheetModal(for:window)
            return
        }
        alert.informativeText = """
        在画面里移动或点击鼠标，小狗会跑过来。停一停，再换个方向试试。

        M 跟随鼠标　D 自动演示　R 重播
        1 光标大小　2 放大全身　3 近看并回正
        4 歪头坐姿　5 侧躺回望\(paw)
        空格 暂停或继续　← → 演示逐帧或近看旋转

        近看时移动鼠标可以吸引它的目光，点击让它歪头。\(click)拖动旋转，滚动或双指捏合缩放。

        只跟随本窗口里的指针。关闭窗口即可退出。
        """
        alert.beginSheetModal(for:window)
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard item.action == #selector(performCommand(_:)), let cmd = Command(rawValue:item.tag),
              let model = content?.canvas.session else { return true }
        let active: Bool
        switch cmd {
        case .throwBall: return model.canThrow
        case .demo: active = model.mode == .demo
        case .portrait: active = model.mode == .portrait && model.pose == .face
        case .sit: active = model.mode == .portrait && model.pose == .seated
        case .rest: active = model.mode == .portrait && model.pose == .resting
        case .follow: active = model.mode == .follow
        case .compact: active = model.compact
        case .lifeSize: active = !model.compact && model.mode != .portrait
        case .pause: item.title = model.paused ? "继续" : "暂停"; active = false
        default: active = false
        }
        item.state = active ? .on : .off
        return true
    }
    private func menus() {
        let main = NSMenu()
        func add(_ title: String) -> NSMenu {
            let menu = NSMenu(title:title)
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        let app = add(name)
        app.addItem(withTitle:"关于"+name,action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"隐藏"+name,action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        let others = app.addItem(withTitle:"隐藏其他",action:#selector(NSApplication.hideOtherApplications(_:)),keyEquivalent:"h")
        others.keyEquivalentModifierMask = [.command,.option]
        app.addItem(withTitle:"全部显示",action:#selector(NSApplication.unhideAllApplications(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"退出"+name,action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let menu = add("视图")
        for c in Command.allCases {
            if c == .handshake && !model.isDoudou { continue }
            if c == .throwBall && model != .tennis { continue }
            if [.compact,.pause,.zoomIn].contains(c) { menu.addItem(.separator()) }
            let (label,key) = model == .tennis && c == .follow ? ("玩网球","m") : c.shortcut
            let item = menu.addItem(withTitle:label,action:#selector(performCommand(_:)),keyEquivalent:key)
            item.tag = c.rawValue
            item.keyEquivalentModifierMask = []
            item.target = self
        }
        content.canvas.menu = menu.copy() as? NSMenu
        let windows = add("窗口")
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"关闭",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let full = windows.addItem(withTitle:"进入全屏幕",action:#selector(NSWindow.toggleFullScreen(_:)),keyEquivalent:"f")
        full.keyEquivalentModifierMask = [.control,.command]
        let helpMenu = add("帮助")
        helpMenu.addItem(withTitle:"操作说明",action:#selector(help),keyEquivalent:"?").target = self
        NSApp.mainMenu = main
        NSApp.windowsMenu = windows
        NSApp.helpMenu = helpMenu
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(delegate.startsOnDesktop ? .accessory : .regular)
app.run()
