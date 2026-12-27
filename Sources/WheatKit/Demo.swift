import Foundation
import simd

public struct Sample {
    public var actor: Motion
    public var target: V2
    public var height: Float
    public var pulse: Float
    public var zoom: Float
    public var pan: V2
    public var time: Float

    public func shot(aspect: Float, compactScale: Float? = nil) -> Shot {
        var frame = Shot()
        frame.pose = actor.pose
        frame.elevation = 0.276
        let compact = compactScale != nil
        frame.scale = compactScale ?? zoom*min(1,aspect/1.75)
        frame.compact = compact
        let k = frame.scale
        let anchor = compact ? V2(aspect*0.5,0.5) : V2(aspect*0.5,0.476)
        let se = sin(frame.elevation), ce = cos(frame.elevation)
        let offset = compact ? V2((actor.position.x-6.7)*0.81,actor.position.y*se) : pan
        frame.dog = anchor + k*(V2(0,1.28)+offset)
        let aimed = target-actor.position
        let overhead = (compact ? Float(1.87) : Float(1.02))*ease(7.35,8.21,time)*ease(9.53,9.08,time)
        // Give the larger relative cursor glyph room beside the tiny silhouette.
        let tip = compact ? 0.20*ease(-0.35,0.95,aimed.x)-0.91*ease(-0.23,-1.23,aimed.x) : 0
        frame.target = frame.dog+V2(aimed.x+tip,aimed.y*se-height*ce-overhead)*k
        frame.marker = 1
        frame.pulse = pulse
        frame.groundOffset = actor.position
        return frame
    }
}

public struct Demonstration {
    public static let seconds = 12
    public static let count = seconds*Motion.hz
    public let samples: [Sample]

    // Cubic Hermite control points for the *target*, never the dog.
    // Timing, planted paw coordinates and spring motion are all from Motion.
    private struct Key {
        var t: Float
        var p: V2
        var v: V2
        init(_ t: Float,_ x: Float,_ z: Float,_ vx: Float = 0,_ vz: Float = 0) {
            self.t=t; self.p=V2(x,z); self.v=V2(vx,vz)
        }
    }
    private static let path: [Key] = [
        Key(0,2.06,0.78),Key(0.96,2.06,0.78),
        Key(1.44,2.57,0.86,1.39,0.1),Key(2.62,4.27,1.08,1.61,0.25),
        Key(3.21,5.94,1.21,3.38,0.07),Key(3.92,8.52,1.24,4.22,0.14),
        Key(4.48,12.83,1.64,8.38,0.48),Key(4.96,16.10,1.87),
        Key(5.12,16.10,1.87),Key(5.41,12.13,4.16,-10.0,3.28),
        Key(5.94,9.53,4.67,-5.30,0.0),Key(6.52,4.78,4.39,-8.5,-0.97),
        Key(7.25,-1.08,3.40,-5.54,-1.75),Key(7.58,-2.59,2.40,-4.36,-6.0),
        Key(7.97,-3.51,-1.0,-1.4,-8.66),Key(8.55,-3.75,-4.86),
        Key(8.78,-3.75,-4.86),Key(9.25,-1.01,-3.16,5.12,6.5),
        Key(9.87,2.06,0.78),Key(12,2.06,0.78)
    ]
    static func cursor(_ t: Float) -> V2 {
        var i=0
        while i<path.count-2 && path[i+1].t<t { i+=1 }
        let a=path[i], b=path[i+1], h=b.t-a.t
        let f=clamp((t-a.t)/h,0,1)
        let s=f*f*(3-2*f)
        return a.p+(b.p-a.p)*s + h*(a.v*(f*(f-1)*(f-1))+b.v*(f*f*(f-1)))
    }
    public init() {
        var actor = Motion()
        var frames = [Sample]()
        frames.reserveCapacity(Self.count)
        for n in 0..<(3*Self.count) {
            let k = n%Self.count
            let t = Float(k)*Motion.dt
            let target = Self.cursor(t)
            let open = ease(0.58,2.64,t)*(1-ease(9.04,10.86,t))
            let sprint = ease(3.42,4.52,t)*(1-ease(7.12,8.31,t))
            let curious = (1-open)
            let height = 1.28+0.28*curious+0.077*sin(t*tau*7/12)+0.407*ease(4.88,5.3,t)*ease(5.93,5.48,t)
            let focus = (height-1.28)*1.24
            actor.step(toward:target,time:t,focus:focus,interest:curious)
            if n<2*Self.count { continue }
            let side = -0.32 - 0.73*ease(0.44,2.18,t)+1.46*ease(2.21,5.45,t)
                - 1.46*ease(5.89,8.75,t)+0.73*ease(9.27,10.86,t)
            let depth = 0.025+0.30*ease(4.9,5.93,t)-0.57*ease(7.4,8.9,t)+0.27*ease(9.04,10.46,t)
            let pan = V2(side,depth)
            let zoom = 0.246-0.033*open-0.038*sprint
            let pulse = max(ease(1.42,0.9,t)*ease(0.89,0.93,t),max(ease(5.73,5.1,t)*ease(5.085,5.13,t),ease(9.08,8.54,t)*ease(8.53,8.56,t)))
            frames.append(Sample(actor:actor,target:target,height:height,pulse:pulse,zoom:zoom,pan:pan,time:t))
        }
        samples=frames
    }
    public func at(_ seconds: Double) -> Sample {
        let tick = Int((seconds*Double(Motion.hz)).rounded())
        return samples[(tick % Self.count + Self.count) % Self.count]
    }
}
