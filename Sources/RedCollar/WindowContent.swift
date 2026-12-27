import AppKit
import RedCollarKit

private let berry = NSColor(srgbRed:0.695,green:0.123,blue:0.144,alpha:1)
private let ink = NSColor(srgbRed:0.210,green:0.188,blue:0.172,alpha:1)

private final class Chip: NSButton {
    private var hover: NSTrackingArea?
    private var over = false { didSet { needsDisplay = true } }
    var chosen = false { didSet { needsDisplay = true; setAccessibilityValue(chosen) } }
    var actionHandler: (() -> Void)?
    init(_ name: String, _ icon: String, _ w: CGFloat, _ help: String) {
        super.init(frame:NSRect(x:0,y:6,width:w,height:36))
        isBordered = false
        setButtonType(.momentaryChange)
        font = .systemFont(ofSize:13,weight:.medium)
        target = self
        action = #selector(pressed)
        configure(name,icon,help)
    }
    required init?(coder: NSCoder) { fatalError() }
    func configure(_ name: String, _ icon: String, _ help: String) {
        title = name
        image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)?
            .withSymbolConfiguration(.init(pointSize:14,weight:.medium))
        imagePosition = name.isEmpty ? .imageOnly : .imageLeading
        toolTip = help
        setAccessibilityLabel(name.isEmpty ? help : name)
        needsDisplay = true
    }
    @objc private func pressed() { actionHandler?() }
    override func updateTrackingAreas() {
        if let hover { removeTrackingArea(hover) }
        let a = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.inVisibleRect,.activeInKeyWindow],
                               owner:self,userInfo:nil)
        addTrackingArea(a); hover = a
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { over = true }
    override func mouseExited(with event: NSEvent) { over = false }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect:bounds,xRadius:18,yRadius:18)
        if chosen { berry.setFill(); shape.fill() }
        if over || isHighlighted {
            ink.withAlphaComponent(isHighlighted ? 0.15 : 0.067).setFill()
            shape.fill()
        }
        let tint: NSColor = chosen ? .white : ink.withAlphaComponent(isEnabled ? 1:0.43)
        let style: [NSAttributedString.Key:Any] = [.foregroundColor:tint,
            .font:NSFont.systemFont(ofSize:13,weight:chosen ? .semibold : .medium)]
        let label = NSAttributedString(string:title,attributes:style)
        let symbols: CGFloat = title.isEmpty ? 16 : 15
        let gap: CGFloat = title.isEmpty ? 0 : 5
        let x = round((bounds.width-label.size().width-symbols-gap)*0.5)
        if let image {
            let s = NSSize(width:symbols,height:symbols)
            let rendered = NSImage(size:s,flipped:false) { r in
                let factor = min(s.width/image.size.width,s.height/image.size.height)
                let w = image.size.width*factor, h = image.size.height*factor
                image.draw(in:NSRect(x:r.midX-w/2,y:r.midY-h/2,width:w,height:h))
                tint.setFill(); r.fill(using:.sourceIn)
                return true
            }
            rendered.draw(in:NSRect(x:x,y:round(bounds.midY-symbols/2),width:symbols,height:symbols),
                          from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
        label.draw(at:NSPoint(x:x+symbols+gap,y:round(bounds.midY-label.size().height/2)))
    }
}

private final class CommandsBar: NSView {
    let follow = Chip("跟随鼠标","cursorarrow",105,"在窗口内移动鼠标（M）")
    let demo = Chip("自动演示","play.square.stack",105,"自动演示（D）")
    let portrait = Chip("近看","move.3d",77,"近看、旋转和缩放（3）")
    let handshake = Chip("握手","hand.raised",73,"和豆豆握手（6）")
    let toss = Chip("抛球","arrow.up.forward.circle",70,"一键抛球（F），也可以在场内拖放网球")
    let size = Chip("光标大小","arrow.down.right.and.arrow.up.left",107,"约 48 点宽（1）")
    let pause = Chip("","pause.fill",36,"暂停（空格）")
    let replay = Chip("","arrow.counterclockwise",36,"重新演示（R）")
    private var splits = [CGFloat]()
    init(_ canvas: Playground) {
        super.init(frame:NSRect(x:0,y:0,width:512,height:48))
        wantsLayer = true
        let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        layer?.backgroundColor = NSColor(srgbRed:1,green:0.992,blue:0.979,alpha:opaque ? 1 : 0.973).cgColor
        layer?.cornerRadius = 24
        layer?.borderWidth = 1
        layer?.borderColor = ink.withAlphaComponent(0.14).cgColor
        layer?.shadowColor = ink.cgColor
        layer?.shadowOffset = CGSize(width:0,height:-3)
        layer?.shadowRadius = 11
        layer?.shadowOpacity = 0.129
        var x: CGFloat = 6
        var actions = canvas.session.model.isDoudou ? [follow,demo,portrait,handshake] : [follow,demo,portrait]
        if canvas.session.model == .tennis {
            follow.configure("玩网球","tennisball.fill","移动追球，轻点扑球，拖动后松开抛球（M）")
            demo.configure("演示","play.square.stack","自动演示（D）")
            actions = [follow,toss,demo,portrait,handshake]
            for (item,width) in zip(actions,[85,70,70,68,70]) {
                item.frame.size.width=CGFloat(width)
            }
            size.frame.size.width=101
        }
        for (i,buttons) in [actions,[size],[pause,replay]].enumerated() {
            if i>0 { splits.append(x+6); x+=14 }
            for button in buttons {
                button.frame.origin.x = x
                x += button.frame.width+2
                addSubview(button)
            }
        }
        frame.size.width = x+4
        follow.actionHandler = { [weak canvas] in canvas?.perform(.follow) }
        demo.actionHandler = { [weak canvas] in canvas?.perform(.demo) }
        toss.actionHandler = { [weak canvas] in canvas?.perform(.throwBall) }
        portrait.actionHandler = { [weak canvas] in canvas?.perform(.portrait) }
        handshake.actionHandler = { [weak canvas] in canvas?.perform(.handshake) }
        size.actionHandler = { [weak canvas] in
            guard let canvas else { return }
            if canvas.session.mode == .portrait { canvas.perform(.lifeSize) }
            else { canvas.perform(canvas.session.compact ? .lifeSize : .compact) }
        }
        pause.actionHandler = { [weak canvas] in canvas?.perform(.pause) }
        replay.actionHandler = { [weak canvas] in canvas?.perform(.replay) }
    }
    required init?(coder: NSCoder) { fatalError() }
    func sync(_ session: PortraitSession) {
        follow.chosen = session.mode == .follow
        if session.model == .tennis {
            toss.isEnabled=session.canThrow
        }
        demo.chosen = session.mode == .demo
        portrait.chosen = session.mode == .portrait && !session.offeringPaw
        handshake.chosen = session.offeringPaw
        if session.mode == .portrait {
            size.configure("看全身","arrow.down.right.and.arrow.up.left","回到全身跟随（2）")
        } else if session.compact {
            size.configure("放大全身","arrow.up.left.and.arrow.down.right","全身体型（2）")
        } else {
            size.configure("光标大小","arrow.down.right.and.arrow.up.left","约 48 点宽（1）")
        }
        pause.configure("",session.paused ? "play.fill":"pause.fill",session.paused ? "继续（空格）":"暂停（空格）")
    }
    override func draw(_ dirtyRect: NSRect) {
        ink.withAlphaComponent(0.16).setFill()
        for x in splits { NSRect(x:x,y:14,width:1,height:20).fill() }
    }
}

final class WindowContent: NSView {
    let canvas: Playground
    private let bar: CommandsBar
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString:"")
    private let status = NSTextField(labelWithString:"")
    private let poses = NSSegmentedControl(labels:["近景","坐姿","侧躺"],trackingMode:.selectOne,target:nil,action:nil)
    init(_ artist: Artist) {
        canvas = Playground(artist)
        bar = CommandsBar(canvas)
        super.init(frame:NSRect(x:0,y:0,width:1040,height:694))
        wantsLayer = true
        icon.image = NSImage(systemSymbolName:"pawprint.fill",accessibilityDescription:nil)
        icon.symbolConfiguration = .init(pointSize:17,weight:.medium)
        icon.contentTintColor = berry
        title.stringValue = artist.model.displayName
        title.font = .systemFont(ofSize:15,weight:.bold)
        title.textColor = ink
        title.sizeToFit()
        status.font = .systemFont(ofSize:13,weight:.medium)
        status.textColor = ink.withAlphaComponent(0.75)
        poses.target = self
        poses.action = #selector(selectPose)
        poses.controlSize = .regular
        poses.segmentStyle = .rounded
        poses.setAccessibilityLabel("查看姿势")
        for i in 0..<3 { poses.setWidth(53,forSegment:i) }
        poses.sizeToFit()
        [canvas,bar,title,icon,status,poses].forEach { addSubview($0) }
        canvas.onChange = { [weak self] in self?.sync() }
        sync()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func selectPose() {
        let commands: [Command] = [.portrait,.sit,.rest]
        guard commands.indices.contains(poses.selectedSegment) else { return }
        canvas.perform(commands[poses.selectedSegment])
    }
    func sync() {
        poses.isHidden = canvas.session.mode != .portrait
        poses.selectedSegment = InspectionPose.allCases.firstIndex(of:canvas.session.pose) ?? 0
        bar.sync(canvas.session)
        status.stringValue = canvas.session.label
        status.sizeToFit()
        needsLayout = true
    }
    override func layout() {
        super.layout()
        canvas.frame = bounds
        let y = bounds.height-24
        bar.frame.origin = NSPoint(x:round(bounds.midX-bar.bounds.midX),y:22)
        poses.frame.origin = NSPoint(x:round(bounds.midX-poses.bounds.midX),y:round(y-poses.bounds.midY))
        title.frame.origin = NSPoint(x:120,y:round(y-title.bounds.midY))
        icon.frame = NSRect(x:94,y:y-10,width:20,height:20)
        status.frame.origin = NSPoint(x:bounds.width-status.bounds.width-24,y:round(y-status.bounds.midY))
    }
}
