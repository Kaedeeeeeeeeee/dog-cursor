import AppKit
import WheatKit

private extension NSColor {
    convenience init(_ hex:Int,_ alpha:CGFloat=1) {
        self.init(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:alpha)
    }
}

private final class Choice: NSButton {
    var chosen = false { didSet { needsDisplay=true } }
    var highlightedFill = false
    var glyph:String { didSet { needsDisplay=true } }
    var pop = false { didSet { needsDisplay=true } }
    private var area:NSTrackingArea?
    var invoke: (() -> Void)?
    init(_ text:String,_ glyph:String,width:CGFloat,help:String) {
        self.glyph=glyph
        super.init(frame:NSRect(x:0,y:0,width:width,height:36))
        title=text
        isBordered=false
        setButtonType(.momentaryChange)
        focusRingType = .none
        toolTip = help
        setAccessibilityLabel(text.isEmpty ? help : text)
        target=self
        action=#selector(didPress)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func didPress() { invoke?() }
    override func updateTrackingAreas() {
        if let area {removeTrackingArea(area)}
        let next=NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.inVisibleRect,.activeInKeyWindow],owner:self)
        addTrackingArea(next);area=next
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event:NSEvent) { pop=true }
    override func mouseExited(with event:NSEvent) { pop=false }
    override func draw(_ dirtyRect:NSRect) {
        let active=chosen && highlightedFill
        let foreground = active ? NSColor.white : (chosen ? NSColor(0x146961) : NSColor(0x5D5954))
        let base: NSColor = active ? NSColor(0x136B65) : (chosen ? NSColor(0xE6F1EB) : .clear)
        let outline=NSBezierPath(roundedRect:bounds.insetBy(dx:0,dy:1),xRadius:17,yRadius:17)
        base.setFill();outline.fill()
        if isHighlighted || pop {
            NSColor(0x37342E,isHighlighted ? 0.14 : 0.055).setFill();outline.fill()
        }
        let text=NSAttributedString(string:title,attributes:[.font:NSFont.systemFont(ofSize:13,weight:chosen ? .semibold : .medium),.foregroundColor:foreground])
        let iconWidth:CGFloat=title.isEmpty ? 16 : 15
        let gap:CGFloat=title.isEmpty ? 0 : 6
        let total=iconWidth+gap+text.size().width
        let x=(bounds.width-total)*0.5
        if let icon = NSImage(systemSymbolName:glyph,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:iconWidth,weight:.semibold)) {
            let target=NSSize(width:iconWidth,height:iconWidth)
            let tinted = NSImage(size:target,flipped:false) { rect in
                let ratio=min(rect.width/icon.size.width,rect.height/icon.size.height)
                let s=NSSize(width:icon.size.width*ratio,height:icon.size.height*ratio)
                icon.draw(in:NSRect(x:(rect.width-s.width)*0.5,y:(rect.height-s.height)*0.5,width:s.width,height:s.height))
                foreground.setFill();rect.fill(using:.sourceIn)
                return true
            }
            tinted.draw(in:NSRect(x:x.rounded(),y:((bounds.height-iconWidth)/2).rounded(),width:iconWidth,height:iconWidth),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
        if !title.isEmpty {text.draw(at:NSPoint(x:(x+iconWidth+gap).rounded(),y:((bounds.height-text.size().height)/2).rounded()))}
    }
}

private final class Dock: NSView {
    let follow=Choice("跟随鼠标","cursorarrow",width:106,help:"跟随鼠标（M）")
    let automatic=Choice("自动演示","play.square.stack",width:106,help:"自动演示（D）")
    let big=Choice("放大","plus.magnifyingglass",width:78,help:"放大观察（2）")
    let tiny=Choice("光标大小","arrow.down.right.and.arrow.up.left",width:104,help:"约 48 pt 宽（1）")
    let pause=Choice("","pause.fill",width:36,help:"暂停（空格）")
    let replay=Choice("","arrow.counterclockwise",width:36,help:"重新演示（R）")
    var dividers: [CGFloat] = []
    init(canvas:Canvas) {
        super.init(frame:NSRect(x:0,y:0,width:512,height:48))
        wantsLayer=true
        layer?.backgroundColor=NSColor(0xFFFDF9,0.962).cgColor
        layer?.cornerRadius=24
        layer?.borderColor=NSColor(0xA09079,0.21).cgColor
        layer?.borderWidth=1
        layer?.shadowColor=NSColor(0x735C3A).cgColor
        layer?.shadowOffset=CGSize(width:0,height:-3)
        layer?.shadowRadius=10
        layer?.shadowOpacity=0.105
        var x:CGFloat=6
        for (i,group) in [[follow,automatic],[big,tiny],[pause,replay]].enumerated() {
            if i != 0 { dividers.append(x+6);x += 14 }
            for button in group {
                button.frame.origin=NSPoint(x:x,y:6)
                addSubview(button)
                x+=button.frame.width+2
            }
        }
        frame.size.width=x+4
        follow.highlightedFill=true
        automatic.highlightedFill=true
        follow.invoke = {[weak canvas] in canvas?.startFollowing()}
        automatic.invoke = {[weak canvas] in canvas?.startDemo()}
        tiny.invoke = {[weak canvas] in canvas?.setCompact(true)}
        big.invoke = {[weak canvas] in canvas?.setCompact(false)}
        pause.invoke = {[weak canvas] in canvas?.togglePause()}
        replay.invoke = {[weak canvas] in canvas?.startDemo()}
    }
    required init?(coder:NSCoder) {fatalError()}
    func sync(_ studio:Studio) {
        follow.chosen = !studio.automatic
        automatic.chosen = studio.automatic
        big.chosen = !studio.compact
        tiny.chosen = studio.compact
        pause.glyph = studio.paused ? "play.fill" : "pause.fill"
        pause.toolTip = studio.paused ? "继续（空格）" : "暂停（空格）"
        pause.setAccessibilityLabel(pause.toolTip!)
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor(0xDDD7CD).setFill()
        for x in dividers {NSRect(x:x,y:14,width:1,height:20).fill()}
    }
}

final class StudioView: NSView {
    let canvas:Canvas
    private let dock:Dock
    private let titleLabel=NSTextField(labelWithString:"小麦")
    private let subtitle=NSTextField(labelWithString:"柯基鼠标")
    private let state=NSTextField(labelWithString:"待机")
    private let dot=NSView()
    private let paw=NSImageView()
    init(painter: Painter) {
        let canvas=Canvas(painter:painter)
        self.canvas=canvas
        dock=Dock(canvas:canvas)
        super.init(frame:NSRect(x:0,y:0,width:960,height:650))
        wantsLayer=true
        addSubview(canvas)
        addSubview(dock)
        paw.image=NSImage(systemSymbolName:"pawprint.fill",accessibilityDescription:nil)
        paw.contentTintColor=NSColor(0xDA7C33)
        paw.symbolConfiguration = .init(pointSize:17,weight:.medium)
        titleLabel.font = .systemFont(ofSize:15,weight:.bold)
        titleLabel.textColor=NSColor(0x3B332D)
        subtitle.font = .systemFont(ofSize:13,weight:.medium)
        subtitle.textColor=NSColor(0x928677)
        state.font = .systemFont(ofSize:13,weight:.medium)
        state.textColor=NSColor(0x62594D)
        dot.wantsLayer=true
        dot.layer?.cornerRadius=3.5
        for v in [dot,paw,titleLabel,subtitle,state] as [NSView] { addSubview(v) }
        canvas.onUpdate = {[weak self] in self?.sync()}
        sync()
    }
    required init?(coder:NSCoder) {fatalError()}
    override func layout() {
        super.layout()
        canvas.frame=bounds
        dock.frame.origin=NSPoint(x:round(bounds.midX-dock.bounds.midX),y:24)
        let center=bounds.maxY-24
        paw.frame=NSRect(x:96,y:center-10,width:20,height:20)
        for (label,x) in [(titleLabel,121),(subtitle,162)] {
            label.sizeToFit()
            label.frame.origin=NSPoint(x:CGFloat(x),y:round(center-label.bounds.midY))
        }
        state.sizeToFit()
        state.frame.origin=NSPoint(x:bounds.maxX-state.bounds.width-26,y:round(center-state.bounds.midY))
        dot.frame=NSRect(x:state.frame.minX-13,y:center-3,width:7,height:7)
    }
    private func sync() {
        let studio=canvas.studio
        dock.sync(studio)
        dot.layer?.backgroundColor=(studio.paused ? NSColor(0xBA9B68) : NSColor(0x2E9686)).cgColor
        state.stringValue = studio.paused ? (studio.automatic ? "已暂停   ←  →  逐帧" : "已暂停") : studio.action.rawValue
        needsLayout=true
    }
}
