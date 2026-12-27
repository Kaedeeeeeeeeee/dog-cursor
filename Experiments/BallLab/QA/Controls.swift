import AppKit

@MainActor @main final class Surface: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let owner = Surface()
        app.delegate = owner
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(owner){app.run()}
    }
    private var win:NSWindow!
    private let scroll=NSScrollView(frame:NSRect(x:30,y:113,width:580,height:132))
    private let notes=NSTextView(frame:NSRect(x:0,y:0,width:565,height:512))
    private let button=NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let slider=NSSlider(value:15,minValue:0,maxValue:100,target:nil,action:nil)
    private let state=NSTextField(labelWithString:"")
    private var timer:Timer?
    private var previous=""
    private var clicks = 0
    private let target=NSWorkspace.shared.frontmostApplication?.processIdentifier
    private let mouse=NSEvent.mouseLocation

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !NSApp.isActive, NSEvent.pressedMouseButtons == 0,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                  eventType: CGEventType(rawValue: .max)!) > 15 else {
            NSApp.terminate(nil)
            return
        }
        let w=NSWindow(contentRect: CGRect(x:1110,y:220,width:640,height:344),
                       styleMask:[.titled,.closable],backing:.buffered,defer:false)
        win=w
        w.title="Doudou · 点击与选择测试"
        w.level = .floating
        w.isReleasedWhenClosed=false
        w.appearance=NSAppearance(named:.aqua)
        w.backgroundColor=NSColor(srgbRed:0.988,green:0.982,blue:0.958,alpha:1)
        w.isRestorable=false
        w.delegate=self
        let root=w.contentView!
        func label(_ title:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight) {
            let l=NSTextField(labelWithString:title)
            l.font=NSFont.systemFont(ofSize:size,weight:weight)
            l.sizeToFit()
            l.frame.origin=CGPoint(x:x,y:y)
            root.addSubview(l)
        }
        label("周末去公园",28,282,23,.semibold)
        label("选中文字、滚动和拖动滑块",28,254,13,.regular)
        button.target=self
        button.action=#selector(toggle)
        button.controlSize = .small
        button.frame=CGRect(x:481,y:284,width:16,height:16)
        button.setAccessibilityLabel("带上网球")
        root.addSubview(button)
        label("带上网球",505,283,14,.medium)
        notes.string = (0..<22).map { i in
            String(format:"%02d  ",i+1) + ["Meet Doudou under the oak tree.", "豆豆想去有草坪的地方玩。", "Remember the green tennis ball.", "傍晚沿河边散步回家。"][i%4]
        }.joined(separator:"\n")
        notes.font = .systemFont(ofSize:17)
        notes.textContainerInset = NSSize(width:9,height:8)
        notes.isEditable=false
        notes.isSelectable=true
        notes.isVerticallyResizable=true
        notes.isHorizontallyResizable=false
        notes.backgroundColor=NSColor(white:1,alpha:1)
        notes.textColor = .black
        notes.autoresizingMask = [.width]
        scroll.hasVerticalScroller=true
        scroll.borderType = .bezelBorder
        scroll.documentView=notes
        root.addSubview(scroll)
        label("散步距离",30,73,14,.medium)
        slider.frame=CGRect(x:121,y:68,width:478,height:24)
        slider.target=self
        slider.action=#selector(changed)
        slider.isContinuous=true
        root.addSubview(slider)
        state.font = .monospacedDigitSystemFont(ofSize:12,weight:.regular)
        state.frame=CGRect(x:30,y:24,width:580,height:20)
        root.addSubview(state)
        w.orderFrontRegardless()
        log("visible=\(w.isVisible) window=\(w.windowNumber) contentOrigin=\(w.convertPoint(toScreen:.zero))")
        snapshot()
        timer=Timer.scheduledTimer(withTimeInterval:0.1,repeats:true){[weak self] _ in
            MainActor.assumeIsolated { self?.snapshot() }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+100) { NSApp.terminate(nil) }
    }
    @objc func toggle(){clicks+=1;snapshot()}
    @objc func changed(){snapshot()}
    func log(_ msg:String) {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("BallLab-Controls-7892.log")
        guard let file = try? FileHandle(forWritingTo: log) else {return}
        _ = try? file.seekToEnd()
        defer { try? file.close() }
        file.write(Data((msg+"\n").utf8))
    }
    func snapshot() {
        if mouse != NSEvent.mouseLocation || target != NSWorkspace.shared.frontmostApplication?.processIdentifier {
            NSApp.terminate(nil)
            return
        }
        let title = "勾选 \(button.state.rawValue)　点击 \(clicks)　已选 \(notes.selectedRange().length) 字　滚动 \(Int(scroll.contentView.bounds.minY))　距离 \(Int(slider.doubleValue))"
        let msg=title+"　未激活 \(!NSApp.isActive)　原前台 \(target==NSWorkspace.shared.frontmostApplication?.processIdentifier)　原鼠标 \(NSEvent.mouseLocation==mouse)"
        if msg != previous {state.stringValue=title;log(msg);previous=msg}
    }
    func windowWillClose(_ notification: Notification){NSApp.terminate(nil)}
    func applicationWillTerminate(_ notification: Notification){timer?.invalidate();log("ended")}
}
