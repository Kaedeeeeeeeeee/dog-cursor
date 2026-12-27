import Foundation
import simd
import WheatKit

public enum PlayMode: String { case demo, follow, portrait }
public enum InspectionPose: String, CaseIterable { case face = "front", seated = "sit", resting = "rest" }

/// Window-local simulation only. This layer never reads a global pointer or
/// installs a tracking tap. All inputs are in AppKit points from the top left.
public final class PortraitSession {
    public var size = V2(1040,694)
    public private(set) var mode = PlayMode.demo
    public private(set) var paused = false
    public private(set) var compact = false
    public private(set) var motion = Motion()
    public private(set) var pose = InspectionPose.face
    public private(set) var inspectionAngle: Float = 0
    public private(set) var inspectionZoom: Float = 1
    public private(set) var tick = 0
    public let model: PortraitModel
    private let show: Showcase
    private var game: Fetch?
    private var reel: TennisReel?
    public var rally: Rally? { mode == .follow ? game?.phase : nil }
    public var canThrow: Bool {
        guard model == .tennis else { return false }
        return rally == nil || rally == .watching || rally == .pleased || rally == .handoff
    }
    public var targetsBall: Bool {
        model == .tennis && (mode == .demo || (mode == .follow && game?.ownsBall == true))
    }
    public var playTop: Float { top }
    public var playBottom: Float { bottom }
    private var court: TennisCourt { TennisCourt(size:area,compact:compact) }
    private func recording() -> TennisReel {
        if let reel, reel.compact == compact { return reel }
        let next = TennisReel(compact:compact)
        reel=next
        return next
    }
    private var greetingAge: Float = 10
    public var offeringPaw: Bool {
        model.isDoudou && mode == .portrait && pose == .seated && greetingAge<2.81
    }
    private var elapsed: Double = 0
    private var aim: V2?
    private var lastSize = V2.zero
    private var previousScale: Float = 0
    private var idle: Float = 0
    private var reactionAge: Float = 10
    private var tiltSign: Float = 1
    private var glance = V2.zero
    private var turn = V2.zero
    private var attention: Float = 0
    private var inspectPitch: Float = 0.113
    private let angle: Float = 0.251
    private let top: Float = 48
    private let bottom: Float = 82
    public init(model: PortraitModel = .redCollar) {
        self.model = model
        show = Showcase(model:model)
    }

    private var area: V2 { V2(size.x,max(120,size.y-top-bottom)) }
    private var center: V2 { V2(size.x*0.5,top+area.y*0.5) }
    private var scale: Float { compact ? Showcase.compactPoints : min(area.y/5.475,size.x/10.86) }
    private var period: Int {
        if model == .tennis && mode == .demo { return TennisReel.ticks }
        let seconds = mode == .demo && !compact ? show.duration : Demonstration.seconds
        return seconds*Motion.hz
    }
    private var clock: Float { Float(tick)*Motion.dt }
    private var runningTime: Float { clock+Float(3-(compact ? 0:show.intro)) }
    private var greetingPose: Bool { model.isDoudou && pose == .seated }
    public var label: String {
        if paused { return mode == .demo ? "已暂停   ← → 逐帧" : "已暂停" }
        if model == .tennis && mode != .portrait {
            if mode == .demo {
                let event=recording().moment(tick)
                return "演示 · "+event.phase.rawValue+" · 点击接手"
            }
            switch game?.phase {
            case .watching: return "移动追球 · 轻点扑球 · 拖放抛球"
            case .aiming: return game?.dragging == true ? "松开抛球" : "拖动瞄准 · 松开扑球"
            case .carrying: return "叼回来 · 点击改放球位置"
            case .chasing: return motion.action == .braking ? "收脚急停" : "追球"
            default: return game?.phase.rawValue ?? ""
            }
        }
        switch mode {
        case .portrait:
            if greetingPose { return offeringPaw ? "握手" : "点击握手 · 拖动旋转" }
            return "拖动旋转 · 滚动缩放"
        case .demo:
            if !compact && clock<Float(show.intro) {
                if model.isDoudou {
                    if clock>5.86 { return "起身" }
                    if clock>2.86 { return "握手" }
                    if clock>1.56 { return "坐下" }
                }
                return "歪头看你"
            }
            return show.sample(runningTime).actor.action.rawValue
        case .follow: return motion.action.rawValue
        }
    }

    private func bounds(_ k: Float) -> SIMD4<Float> {
        let sx = max(0.1,(size.x*0.5/k-3.24)/Companion.stride)
        let dy = area.y*0.5/k
        let v = sin(angle)*Companion.stride
        return F4(-sx,min(-0.1,(2.182-dy)/v),sx,max(0.1,(dy-1.99)/v))
    }
    private func resize() {
        if model == .tennis, game != nil {
            game?.resize(court)
            if let game { motion=game.motion }
            return
        }
        let k = scale
        if previousScale>0 && (previousScale != k || lastSize != size) {
            let factor = previousScale/k
            let at = motion.position*factor
            let b = bounds(k)
            let goal = V2(limit(at.x,b.x,b.z),limit(at.y,b.y,b.w))
            motion.translate(goal-motion.position)
        }
        previousScale = k
        lastSize = size
    }

    public func replay() {
        elapsed = 0
        paused = false
        mode = .demo
        game = nil
        tick = 0
        aim = nil
    }
    public func pause() {
        paused.toggle()
        if paused && rally == .aiming { leave() }
    }
    public func step(_ offset: Int) {
        if mode == .portrait {
            orbit(V2(-10.5*Float(offset),0))
            return
        }
        if mode != .demo { replay() }
        paused = true
        elapsed = 0
        tick = ((tick+2*offset)%period+period)%period
    }
    public func follow() {
        paused = false
        guard mode != .follow else { return }
        let view = frame()
        if model == .tennis {
            let root = view.ground ?? .zero
            if mode == .demo {
                game=recording().moment(tick)
                game?.takeControl(in:court)
            } else {
                game=Fetch(court:court,position:root,heading:view.actor.heading)
                elapsed=0
            }
            if let game { motion=game.motion }
            mode = .follow
            aim=nil
            idle=0
            tick %= period
            return
        }
        let k = scale
        let pos = (view.anchor*size-center)/(k*Companion.stride)
        let b = bounds(k)
        let world = V2(limit(pos.x,b.x,b.z),limit(pos.y/sin(angle),b.y,b.w))
        if mode == .demo {
            motion = show.sample(runningTime).actor
            motion.translate(world-motion.position)
        } else {
            motion = Motion(position:world,heading:view.actor.heading)
            motion.step(toward:world,time:clock)
        }
        mode = .follow
        aim = nil
        idle = 0
        previousScale = k
        lastSize = size
        elapsed = 0
        tick %= period
    }
    public func inspect(_ view: InspectionPose = .face) {
        mode = .portrait
        game = nil
        pose = view
        compact = false
        paused = false
        inspectionAngle = 0
        inspectPitch = greetingPose ? PortraitFrame.greeting().elevation : PortraitFrame.study(view.rawValue).elevation
        greetingAge = 10
        inspectionZoom = 1
        reactionAge = 10
        aim = nil
        glance = .zero
        turn = .zero
        attention = 0
        tick = 0
        elapsed = 0
    }
    public func small(_ enabled: Bool) {
        if mode == .portrait { follow() }
        guard compact != enabled else { return }
        compact = enabled
        if mode == .demo {
            if model == .tennis { return }
            let intro = show.intro*Motion.hz
            tick = compact ? max(0,tick-intro) : tick+intro
        } else { resize() }
    }

    public func point(_ p: V2) {
        aim=p
        idle=0
        if !paused { game?.point(p-V2(0,top)) }
    }
    public func leave() {
        aim=nil
        idle=0
        game?.leave()
    }
    public func beginBall(at p: V2) {
        guard model == .tennis, mode == .follow, !paused else { return }
        let event=p-V2(0,top)
        if rally == .carrying { game?.retarget(at:event) }
        else { game?.press(at:event) }
    }
    public func releaseBall(at p: V2) {
        guard model == .tennis, mode == .follow, !paused else { return }
        game?.release(at:p-V2(0,top))
    }
    public func quickThrow() {
        guard model == .tennis else { return }
        follow()
        game?.quickThrow()
    }
    public func react() {
        if mode == .portrait && greetingPose {
            if !paused { offerPaw() }
            return
        }
        reactionAge = 0
        tiltSign *= -1
    }
    public func offerPaw() {
        guard model.isDoudou else { return }
        if mode != .portrait || !greetingPose { inspect(.seated) }
        paused = false
        // Let the lifted paw return to its contact before playing again.
        if !offeringPaw { greetingAge = 0 }
    }
    public func orbit(_ delta: V2) {
        guard mode == .portrait else { return }
        inspectionAngle -= 0.008*delta.x
        inspectionAngle = atan2(sin(inspectionAngle),cos(inspectionAngle))
        let low: Float = pose == .face ? -0.264 : pose == .resting ? 0.204 : 0.041
        inspectPitch = limit(inspectPitch+delta.y*0.004,low,pose == .face ? 0.681 : 1.125)
    }
    public func zoom(_ amount: Float) {
        guard mode == .portrait else { return }
        inspectionZoom = pose == .face ? limit(inspectionZoom*exp(amount),0.51,1.47)
                                        : limit(inspectionZoom*exp(amount),0.67,2.14)
    }

    private func advanceLive() {
        resize()
        if model == .tennis {
            game?.step()
            if let game { motion=game.motion }
            return
        }
        let k = scale
        let b = bounds(k)
        let axis = V2(cos(motion.heading),sin(motion.heading))
        var target = motion.position+Motion.homeRadius*axis
        var focus: Float = 0
        if let aim {
            let pointer = (aim-center)/k
            let ground = V2(pointer.x,(pointer.y+0.49*cos(angle))/sin(angle))/Companion.stride
            let offset = ground-motion.position
            let distance = length(offset)
            let unit = offset/max(distance,0.00001)
            let stop = ground - min(Motion.homeRadius,distance)*unit
            let dest = V2(limit(stop.x,b.x,b.z),limit(stop.y,b.y,b.w))
            let remaining = length(dest-motion.position)
            // When the pointer is beyond a corner, the facing vector and
            // admissible movement can become nearly perpendicular. Once the
            // residual is sub-point in compact mode, finish the turn in place.
            let tolerance: Float = compact ? 0.078 : 0.018
            if remaining<tolerance {
                target = motion.position + unit*min(distance,Motion.homeRadius-0.003)
            } else {
                let dir = remaining>0.165 ? normalize(dest-motion.position) : unit
                target = dest+min(Motion.homeRadius,distance)*dir
            }
            if distance<0.185 { target = motion.position }
            focus = limit((motion.position.y*Companion.stride*sin(angle)-pointer.y-0.404)*0.519,-1,1)
        }
        motion.step(toward:target,time:clock,focus:focus,interest:smooth(0.39,1.43,idle),
                    boundary:b,allowBound:compact)
    }

    var playbackRate: Double { mode == .follow && compact ? 1.29 : 1 }
    public func advance(seconds: Double) {
        guard !paused else { return }
        elapsed += min(max(0,seconds),0.1)*Double(Motion.hz)*playbackRate
        while elapsed>=1 {
            tick = (tick+1)%period
            elapsed -= 1
            idle += Motion.dt
            reactionAge += Motion.dt
            greetingAge += Motion.dt
            if mode == .follow { advanceLive() }
            if mode == .portrait {
                let look = aim.map { ($0-center)/(area*0.5) } ?? .zero
                let g = V2(limit(-look.x,-1,1),limit(-look.y,-1,1))
                // The eyes acquire the target quickly. The neck follows
                // that direction with more inertia, including on reversals.
                let fast = 1-exp(-17.6*Motion.dt)
                glance += (g-glance)*fast
                attention += ((aim == nil ? 0 : 1)-attention)*fast
                turn += (glance-turn)*(1-exp(-5.81*Motion.dt))
            }
        }
    }

    // The photo poses keep their individual shoulder, elbow, heel and tail
    // contacts except for the foreleg that reaches out during a handshake.
    private func stillLife(_ tilt: Float) -> PortraitFrame {
        var f = greetingPose ? PortraitFrame.greeting() : PortraitFrame.study(pose.rawValue)
        let rest = pose == .resting
        let moment = Showcase.listening(clock)
        let orientation = f.actor.heading+f.actor.yaw+inspectionAngle
        let look = V2(turn.x*sin(orientation),turn.y)
        let gaze = V2(glance.x*sin(orientation),glance.y)
        let shift = smooth(0,1.4,abs(inspectionAngle))
        f.actor.heading += inspectionAngle
        f.actor.pitch += 0.136*look.y+0.42*(moment.pitch-0.106)
        f.actor.yaw += 0.196*look.x+moment.yaw*0.58
        f.actor.roll += 0.651*tilt + (moment.roll-0.161)*(rest ? 0.13 : 0.46)
        f.actor.blink = moment.blink
        f.actor.smile = limit(0.235+0.194*moment.smile+abs(tilt)*1.23)
        f.actor.glance = f.actor.glance * (0.61*(1-attention)) + gaze*0.92
        f.actor.breathing = moment.breathing*0.82
        f.actor.head += (moment.head-Companion.skull)*0.648 + V3(0,0,0.042*look.x)
        f.actor.swing = moment.swing
        f.actor.wagLag = moment.wagLag
        for i in 0..<2 { f.actor.ears[i] += moment.ears[i]*0.815 }
        if greetingPose { f.actor.offerPaw(at:greetingAge) }
        f.elevation = inspectPitch
        f.anchor = center/size
        if !rest {
            f.focus.x -= 0.505*shift
            f.focalLength += 2.93*shift
        }
        let close = smooth(1.018,2.067,inspectionZoom)
        f.focus = lerp(f.focus,f.actor.head+V3(0.047,-0.154,0),close)
        let fit = rest ? min(area.y*0.295,size.x*0.197) :
                         min(area.y*(0.252-0.027*shift),size.x*0.205)
        f.scale = fit*inspectionZoom/size.y
        return f
    }

    public func frame() -> PortraitFrame {
        let tilt = tiltSign*smooth(0,0.234,reactionAge)*smooth(1.041,0.514,reactionAge)*0.278
        switch mode {
        case .demo:
            let time=(Double(tick)+(model == .tennis ? elapsed:0))/Double(Motion.hz)
            var result = model == .tennis ? recording().frame(at:time,size:area) : show.frame(at:time,size:area,small:compact)
            result.anchor.y = (top+result.anchor.y*area.y)/size.y
            if let cursor = result.cursor { result.cursor = V2(cursor.x,(top+cursor.y*area.y)/size.y) }
            result.scale *= area.y/size.y
            return result
        case .portrait:
            if pose != .face { return stillLife(tilt) }
            var f = PortraitFrame.study("front")
            let g = V2(glance.x*cos(inspectionAngle),glance.y)
            f.actor = Showcase.listening(clock,turn:turn.x*cos(inspectionAngle)*0.22,tilt:tilt)
            f.actor.heading = .pi/2 + inspectionAngle
            f.actor.glance = g*0.88
            f.actor.smile = limit(f.actor.smile+1.38*abs(tilt))
            f.actor.pitch += 0.138*turn.y
            f.elevation = inspectPitch
            f.scale = min(area.y*0.47,size.x*0.45)*inspectionZoom/size.y
            f.anchor = center/size
            f.focus = lerp(V3(0,1.52,0),V3(1.251,2.243,0),smooth(0.514,0.953,inspectionZoom))
            return f
        case .follow:
            resize()
            if let game {
                var result=game.frame()
                if elapsed>0.00001 {
                    // A value-copy preview gives a zero-lag next sample without
                    // advancing the real game or applying a pickup twice.
                    var preview=game
                    preview.step()
                    result.interpolate(to:preview.frame(),fraction:Float(elapsed))
                }
                result.anchor.y=(top+result.anchor.y*area.y)/size.y
                result.scale *= area.y/size.y
                return result
            }
            var f = PortraitFrame()
            f.actor = Companion(motion,listen:smooth(0.266,0.919,idle))
            f.actor.roll += tilt
            f.actor.smile = limit(f.actor.smile+1.2*abs(tilt))
            f.anchor = (center+motion.position*V2(1,sin(angle))*scale*Companion.stride)/size
            f.scale = scale/size.y
            f.focalLength = 50
            f.elevation = angle
            f.focus = V3(0,1.525,0)
            f.compact = compact
            f.ground = motion.position*Companion.stride
            return f
        }
    }
}
