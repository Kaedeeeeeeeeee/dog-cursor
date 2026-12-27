import Foundation
import simd
import WheatKit

/// A close portrait bookends Wheat's movement track. Both use the same skinned
/// model. The added three seconds keep the still, inquisitive expression in view
/// before the cursor starts moving. The 48 pt pass skips the portrait.
public struct Showcase {
    public static let seconds = Demonstration.seconds+3
    public static let compactPoints: Float = 9.7
    static let hz = Motion.hz
    let tape = Demonstration()
    public let model: PortraitModel
    public var intro: Int { model == .doudou ? 7 : 3 }
    public var duration: Int { Demonstration.seconds + intro }
    public init(model: PortraitModel = .redCollar) { self.model = model }
    func sample(_ t: Float) -> Sample { tape.at(Double(max(0,t-3))) }

    static func eyelids(_ time: Float, _ marks: [Float]) -> Float {
        var amount: Float = 0
        for mark in marks {
            let x = time-mark
            amount = max(amount,smooth(-0.068,0.01,x)*smooth(0.118,0.024,x))
        }
        return amount
    }

    static func listening(_ t: Float, turn: Float = 0, tilt: Float = 0) -> Companion {
        let phase = tau*t
        let pose = 0.204*cos(phase/4+0.09) + 0.044*sin(phase*3/4+0.13)
        let bob = sin(phase*5/12)
        let flick = exp(-18*pow(sin(phase*0.2083333-0.91),2))*sin(phase*3.0)
        var dog = Companion()
        dog.roll = limit(pose + tilt,-0.416,0.416)
        dog.yaw = 0.053*sin(phase/4) + turn
        dog.pitch = 0.106 + 0.024*cos(phase/3 - 0.49)
        dog.head += V3(0.007*cos(phase/2),bob*0.021,0.173*sin(dog.yaw))
        dog.body.y += bob*0.015
        dog.breathing = bob*0.020
        dog.ears[0] = V2(flick*0.192+0.046*cos(phase/3),0.08*sin(phase/3+0.7)-0.094*flick)
        dog.ears[1] = V2(-0.061*flick-0.06*cos(phase/3),0.044*sin(phase/2))
        dog.glance = V2(0.066*sin(phase/2+0.65),0.105+0.056*sin(phase/4))
        dog.wag = 0.521*sin(phase*1.5)
        dog.wagLag = -0.418*cos(phase*1.5)
        dog.plume = 0.436+0.069*sin(phase*1.5+0.7)
        dog.swing = 0.102*flick + 0.053*sin(phase)
        dog.smile = 0.192 + 0.404*smooth(-0.45,0.968,cos(phase/3-0.301))
        dog.blink = eyelids(t,[0.843,2.896,5.209,7.343,7.61,10.21,13.896])
        return dog
    }

    public func frame(at seconds: Double, size: V2, small: Bool = false) -> PortraitFrame {
        let span = small ? Demonstration.seconds : duration
        let cycle = span*Self.hz
        let tick = Int((seconds*Double(Self.hz)).rounded())
        let elapsed = Float((tick%cycle+cycle)%cycle)*Motion.dt
        let extended = model == .doudou && !small
        // The walking tape keeps its original clock and contact positions.
        let t = extended ? max(0,elapsed-Float(intro-3)) : elapsed
        let s = sample(small ? t+3 : t)
        let actor = s.actor
        let aspect = size.x/size.y
        let sprint = smooth(3.23,4.3,s.time)*smooth(8.81,7.33,s.time)
        let open = smooth(0.71,2.42,s.time)*smooth(10.90,9.127,s.time)
        let k = small ? Self.compactPoints/size.y :
            (0.228 - 0.029*open - 0.052*sprint)*min(1,aspect/1.745)
        var out = PortraitFrame()
        out.scale = k
        out.compact = small
        out.focalLength = 50
        out.elevation = 0.244
        out.focus = V3(0,1.526,0)
        out.actor = Companion(actor,listen:1-open)
        out.ground = actor.position*Companion.stride
        let spanX = small ? limit((size.x/Self.compactPoints-7.6)/18,0,1) : 1
        let overhead = smooth(7.31,8.117,s.time)*smooth(9.348,8.993,s.time)
        let pan = small ? V2((actor.position.x-5.1)*spanX,actor.position.y*0.256) :
            V2(s.pan.x+0.163*cos(actor.heading),s.pan.y-0.039+overhead*0.174)
        out.anchor += k*pan/V2(aspect,1)
        let v = (s.target-actor.position)*Companion.stride
        let lifted = smooth(7.483,8.415,s.time)*smooth(9.387,8.96,s.time)
        let height = s.height + 0.681 + (small ? 1.328 : 0.882)*lifted
        let xOffset = small ? 0.321*smooth(-0.16,0.94,v.x)-1.388*smooth(-0.27,-1.43,v.x) : 0
        let target = V2(v.x+xOffset,v.y*sin(out.elevation)-(height-out.focus.y)*cos(out.elevation))
        out.cursor = out.anchor + target*k/V2(aspect,1)
        out.pulse = s.pulse
        if small { return out }

        let portraitTime = extended ? min(elapsed,max(2.191,t)) : t
        let moment = t>10 ? t-Float(Self.seconds) : portraitTime
        let pullback = extended ? smooth(2.884,1.531,moment) : smooth(3.955,2.594,moment)
        let zoom = smooth(-1.677,-0.054,moment)*pullback
        let face = smooth(-1.517,-0.041,moment)*smooth(4.277,3.084,moment)
        if face>0 || zoom>0 {
            let swivel = smooth(0.37,1.85,moment)*smooth(3.926,2.196,moment)
            let peer = smooth(0.28,1.208,moment)*smooth(2.889,2.114,moment)
            var pose = Self.listening(moment,turn:0.017+0.402*swivel)
            pose.heading = .pi/2-0.012 + 0.674*swivel
            pose.wag *= 0.49
            pose.wagLag *= 0.49
            pose.plume -= 0.577
            pose.pitch -= 0.156*swivel
            pose.roll *= 1-0.859*swivel
            pose.glance.x += peer*0.815
            let current = out.actor
            out.actor.heading = lerp(current.heading,pose.heading,face)
            out.actor.yaw = lerp(current.yaw,pose.yaw,face)
            out.actor.pitch = lerp(current.pitch,pose.pitch,face)
            out.actor.roll = lerp(current.roll,pose.roll,face)
            out.actor.head = lerp(current.head,pose.head,face)
            out.actor.body = lerp(current.body,pose.body,face)
            out.actor.blink = lerp(current.blink,pose.blink,face)
            out.actor.smile = lerp(current.smile,pose.smile,face)
            out.actor.glance += face*(pose.glance-current.glance)
            out.actor.breathing = lerp(current.breathing,pose.breathing,face)
            out.actor.swing = lerp(current.swing,pose.swing,face)
            for i in 0..<2 { out.actor.ears[i] += face*(pose.ears[i]-current.ears[i]) }
            out.actor.wag = lerp(current.wag,pose.wag,face)
            out.actor.wagLag = lerp(current.wagLag,pose.wagLag,face)
            out.actor.plume = lerp(current.plume,pose.plume,face)
            out.anchor += (V2(repeating:0.5)-out.anchor)*zoom
            out.focus = lerp(out.focus,Companion.skull+V3(0.126,-0.217,0),zoom)
            out.elevation = lerp(out.elevation,0.129,zoom)
            out.scale = lerp(k,0.469*min(1,aspect/1.062),zoom)
            out.focalLength = 1/lerp(1/out.focalLength,1/5.4,zoom)
            out.cursorOpacity = smooth(0.332,0.05,zoom)
            if out.cursorOpacity == 0 { out.cursor = nil }
        }
        if extended && elapsed < 7.581 {
            meetDoudou(&out,at:elapsed,aspect:aspect)
        }
        return out
    }
}
