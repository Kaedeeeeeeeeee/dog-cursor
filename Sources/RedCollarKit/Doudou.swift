import Foundation
import simd
import WheatKit

extension Companion {
    // A second seated attitude, facing across the room. The near forepaw
    // is the dog's right one (+Z, on the left in the head-on camera).
    static func greeting() -> Companion {
        var p = seated()
        p.heading = 2.105
        p.yaw = -0.538
        p.pitch = 0.208
        p.roll = -0.168
        p.paws[0] = V3(1.183,0,0.479)
        p.paws[1] = V3(0.944,0,-0.579)
        p.pawTurns[1] = -0.227
        p.glance = V2(0.066,0.155)
        return p
    }

    // The eyes find the hand first. Weight transfers to the other leg,
    // then the elbow folds, the wrist reaches and the toes hang relaxed.
    mutating func offerPaw(at t: Float) {
        guard sitting, t>0 && t<2.81 else { return }
        func beat(_ a: Float,_ b: Float,_ c: Float,_ d: Float) -> Float {
            smooth(a,b,t)*smooth(d,c,t)
        }
        let see = beat(0,0.166,0.815,1.151)
        let dip = beat(0.143,0.574,0.842,1.485)
        let support = beat(0.174,0.562,1.876,2.51)
        let up = beat(0.352,0.851,1.736,2.309)
        let nod = beat(1.109,1.554,2.068,2.699)
        let settle = beat(0.758,0.943,0.994,1.263)
        let turn = beat(0.105,0.429,0.991,1.636)
        let flick = sin((t-0.165)*17.42)*beat(0.15,0.368,0.466,1.061)
        pawLift = up
        let arc = 4*up*(1-up)
        paws[0] = lerp(paws[0],V3(1.703,0.815,0.532),up)
        paws[0] += V3(-0.156*arc,0.109*arc-0.043*settle+0.023*nod,0.042*arc)
        pawTurns[0] += 0.058*up
        toes[0] = -0.467*up-0.469*arc+0.097*settle
        body += V3(-0.064,-0.027,-0.059)*support
        bend -= 0.058*support
        head += V3(0.115*dip+0.018*nod,-0.124*dip+0.028*nod,0.047*turn-0.089*support)
        pitch += -0.438*dip+0.031*nod
        yaw += 0.213*turn-0.049*nod
        roll += 0.116*dip+0.362*nod
        glance += V2(0.414*see-0.117*turn,-0.907*see+0.166*nod)
        ears[0] += V2(flick*0.124,0.17*turn-0.073*nod)
        ears[1] += V2(-flick*0.085,0.097*nod-0.084*turn)
        swing += 0.312*sin(9.37*t-0.503)*support+0.193*turn
        wagLag += 0.611*sin(9.184*t-0.299)*support
        smile = limit(smile+0.704*nod-0.135*dip)
        blink = max(blink,Showcase.eyelids(t,[0.295,2.413]))
    }

    // Blend the rig before skinning. The elbows, collar and tail retain
    // a common frame and each paw takes a small step into the new stance.
    mutating func sit(towards seat: Companion, amount k: Float) {
        guard k>0 else { return }
        if k>=1 { self=seat; return }
        sitting = true
        rise = 1-k
        heading = lerp(heading,seat.heading,k)
        head = lerp(head,seat.head,k)
        body = lerp(body,seat.body,k)
        spine = lerp(spine,seat.spine,k)
        bend = lerp(bend,seat.bend,k)
        lengthScale = lerp(lengthScale,seat.lengthScale,k)
        breathing = lerp(breathing,seat.breathing,k)
        pitch = lerp(pitch,seat.pitch,k)
        roll = lerp(roll,seat.roll,k)
        yaw = lerp(yaw,seat.yaw,k)
        glance += k*(seat.glance-glance)
        blink = lerp(blink,seat.blink,k)
        smile = lerp(smile,seat.smile,k)
        for i in 0..<2 { ears[i] += k*(seat.ears[i]-ears[i]) }
        swing = lerp(swing,seat.swing,k)
        wag = lerp(wag,seat.wag,k)
        wagLag = lerp(wagLag,seat.wagLag,k)
        plume = lerp(plume,seat.plume,k)
        for i in 0..<4 {
            let start: Float = [0.042,0.439,0.106,0.285][i]
            let stride = smooth(start,start+(i<2 ? 0.414 : 0.709),k)
            paws[i] = lerp(paws[i],seat.paws[i],stride)
            pawTurns[i] = lerp(pawTurns[i],seat.pawTurns[i],stride)
            paws[i].y += 0.096*sin(.pi*stride)
        }
    }
}

extension PortraitFrame {
    /// A neutral portrait in the second, oblique sitting pose. No camera
    /// changes occur when the viewer triggers a handshake.
    public static func greeting(at time: Float = 0) -> Self {
        var f = Self()
        f.actor = .greeting()
        f.actor.offerPaw(at:time)
        f.focus = V3(0.511,1.369,0.043)
        f.elevation = 0.244
        f.scale = 0.257
        f.focalLength = 6.38
        return f
    }

    /// Four seconds around the same handoff, with a looping idle on each end.
    public static func greetingLoop(at seconds: Float) -> Self {
        greetingBeat(at:seconds-4*floor(seconds/4))
    }

    static func greetingBeat(at time: Float) -> Self {
        var f = greeting(at:time-0.66)
        let theta = time*tau/4
        let inhale = sin(theta*2-0.23)
        let flick = exp(-16*pow(sin(theta-0.48),2))*sin(10*theta)
        f.actor.head.y += 0.012*inhale
        f.actor.breathing = 0.018*inhale
        f.actor.roll += 0.056*cos(3*theta+0.876)
        f.actor.ears[0] += V2(flick*0.127,0.052*sin(theta*2))
        f.actor.ears[1] += V2(-flick*0.104,0.042*sin(theta*3))
        f.actor.swing += 0.082*cos(4*theta+0.227)
        f.actor.wagLag += 0.431*sin(6*theta)
        f.actor.glance.x += 0.111*cos(2*theta)
        f.actor.glance.y += 0.043*sin(3*theta)
        return f
    }
}

extension Showcase {
    func meetDoudou(_ out: inout PortraitFrame, at t: Float, aspect: Float) {
        let k = smooth(1.437,2.602,t)*smooth(7.302,5.862,t)
        let sit = PortraitFrame.greetingBeat(at:t-2.201)
        out.actor.sit(towards:sit.actor,amount:k)
        out.anchor += k*(sit.anchor-out.anchor)
        out.focus = lerp(out.focus,sit.focus,k)
        out.elevation = lerp(out.elevation,sit.elevation,k)
        out.scale = lerp(out.scale,sit.scale*min(1,aspect/1.036),k)
        out.focalLength = 1/lerp(1/out.focalLength,1/sit.focalLength,k)
        out.cursorOpacity *= smooth(6.993,7.581,t)
        if out.cursorOpacity==0 { out.cursor=nil }
    }
}
