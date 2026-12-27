import AppKit
import RedCollarKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow!
    private var content: WindowContent!
    private let inspect = CommandLine.arguments.contains("--inspection")
    private let model: PortraitModel = {
        let id=Bundle.main.bundleIdentifier
        if id == "local.dogcursor.DoudouPlay" || CommandLine.arguments.contains("--tennis") { return .tennis }
        if id == "local.dogcursor.Doudou" || CommandLine.arguments.contains("--doudou") { return .doudou }
        return .redCollar
    }()
    private var name: String { model.displayName }
    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let renderer = try Artist(model:model)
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
                    let msg = "\(renderer.model.displayName) Metal frame completed on \(renderer.device.name), \(v.drawableSize), \(duration*1000) ms\n"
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
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let canvas=content?.canvas else { return }
        canvas.isPaused = canvas.session.paused || !window.occlusionState.contains(.visible)
    }
    func windowDidChangeBackingProperties(_ notification: Notification) { content?.canvas.refresh() }
    @objc private func performCommand(_ item: NSMenuItem) {
        guard let command = Command(rawValue:item.tag) else { return }
        content.canvas.perform(command)
    }
    @objc private func help() {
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
app.setActivationPolicy(.regular)
app.run()
