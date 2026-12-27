import AppKit
import WheatKit

final class Delegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    private var window:NSWindow!
    private var studio:StudioView!
    func applicationDidFinishLaunching(_ notification:Notification) {
        do {
            let painter=try Painter()
            studio=StudioView(painter:painter)
            let w=NSWindow(contentRect:studio.frame,styleMask:[.titled,.closable,.resizable,.miniaturizable,.fullSizeContentView],
                           backing:.buffered,defer:false)
            window=w
            w.title="小麦 · 柯基鼠标"
            w.titlebarAppearsTransparent=true
            w.titleVisibility = .hidden
            w.titlebarSeparatorStyle = .none
            w.isReleasedWhenClosed=false
            w.appearance=NSAppearance(named:.aqua)
            w.backgroundColor=NSColor(srgbRed:0.966,green:0.951,blue:0.918,alpha:1)
            w.minSize=NSSize(width:625,height:438)
            w.acceptsMouseMovedEvents=true
            w.contentView=studio
            w.delegate=self
            w.center()
            buildMenu()
            w.makeKeyAndOrderFront(nil)
            w.makeFirstResponder(studio.canvas)
            if CommandLine.arguments.contains("--inspection") {
                // Build-script smoke test: require a real completed presentation,
                // even when the display link has stopped for a covered window.
                let out=FileHandle.standardOutput
                studio.canvas.onGPUFrame = { [weak self] time in
                    guard let canvas=self?.studio.canvas, canvas.onGPUFrame != nil else {return}
                    canvas.onGPUFrame=nil
                    let result = "Metal frame completed on \(painter.device.name) · \(canvas.drawableSize) · \(time*1000) ms\n"
                    out.write(Data(result.utf8))
                }
                studio.layoutSubtreeIfNeeded()
                DispatchQueue.main.async { [weak self] in self?.studio.canvas.draw() }
            } else { NSApp.activate(ignoringOtherApps:true) }
        } catch {
            let alert=NSAlert(error:error)
            alert.messageText="无法创建 Metal 预览"
            alert.informativeText=String(describing:error)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
    func windowDidChangeOcclusionState(_ notification:Notification) {
        guard let studio, let window else { return }
        studio.canvas.isPaused = studio.canvas.studio.paused || !window.occlusionState.contains(.visible)
    }
    func windowDidChangeBackingProperties(_ notification:Notification) { studio.canvas.redraw() }
    @objc private func control(_ item:NSMenuItem) {
        let v=studio.canvas
        switch item.tag {
        case 0:v.startFollowing()
        case 1:v.startDemo()
        case 2:v.setCompact(true)
        case 3:v.setCompact(false)
        case 4:v.togglePause()
        case 5:v.step(-1)
        case 6:v.step(1)
        default:v.startDemo()
        }
    }
    private func buildMenu() {
        let main=NSMenu()
        let appItem=NSMenuItem(), controls=NSMenuItem(), windowItem=NSMenuItem()
        main.addItem(appItem);main.addItem(controls);main.addItem(windowItem)
        let app=NSMenu(title:"小麦")
        app.addItem(withTitle:"隐藏小麦",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(.separator())
        app.addItem(withTitle:"退出小麦",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        appItem.submenu=app
        let menu=NSMenu(title:"预览")
        let shortcuts=[("跟随鼠标","m"),("自动演示","d"),("光标大小","1"),("放大","2"),("暂停或继续"," "),
                       ("演示上一帧","\u{F702}"),("演示下一帧","\u{F703}"),("重新演示","r")]
        for (i,item) in shortcuts.enumerated() {
            if i==2 || i==4 || i==7 {menu.addItem(.separator())}
            let option=menu.addItem(withTitle:item.0,action:#selector(control(_:)),keyEquivalent:item.1)
            option.keyEquivalentModifierMask=[]
            option.tag=i
            option.target=self
        }
        controls.submenu=menu
        let windows=NSMenu(title:"窗口")
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"关闭",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        windowItem.submenu=windows
        NSApp.mainMenu=main
        NSApp.windowsMenu=windows
    }
}

let app=NSApplication.shared
let delegate=Delegate()
app.delegate=delegate
app.setActivationPolicy(.regular)
app.run()
