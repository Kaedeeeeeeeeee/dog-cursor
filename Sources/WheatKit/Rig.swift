import Foundation
import simd

public typealias V2 = SIMD2<Float>
public typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>

let tau = 2 * Float.pi
@inline(__always) func clamp(_ x: Float, _ a: Float, _ b: Float) -> Float { min(b, max(a,x)) }
@inline(__always) func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let s = clamp((x-a)/(b-a),0,1)
    return s*s*(3-2*s)
}
func rotate(_ v: V2, by angle: Float) -> V2 {
    V2(v.x*cos(angle) - v.y*sin(angle), v.x*sin(angle) + v.y*cos(angle))
}
func angularDelta(_ x: Float) -> Float { atan2(sin(x),cos(x)) }
func basis(yaw: Float, pitch: Float, roll: Float) -> simd_float3x3 {
    let f = V3(cos(yaw)*cos(pitch),sin(pitch),sin(yaw)*cos(pitch))
    let r = V3(-sin(yaw),0,cos(yaw))
    let u = cross(r,f)
    return simd_float3x3(columns: (f, u*cos(roll)+r*sin(roll), r*cos(roll)-u*sin(roll)))
}

/// All rig coordinates are in body space. +X is forward, +Y up, ±Z lateral.
/// Wrists and paws stay independent of the animated ribcage.
public struct DogPose {
    public var heading: Float = 0.50
    public var torso: V3 = V3(0,0.88,0)
    public var spinePitch: Float = 0
    public var breath: Float = 0
    public var stretch: Float = 1
    public var head: V3 = V3(0.97,1.465,0)
    public var headYaw: Float = 0.36
    public var headPitch: Float = 0.065
    public var headRoll: Float = -0.08
    public var earLeft = V2(0,0)
    public var earRight = V2(0,0)
    public var blink: Float = 0
    public var smile: Float = 0.9
    public var gaze = V2(0,0)
    public var tailYaw: Float = -0.27
    public var tailPitch: Float = 0.70
    public var pendantSwing: Float = 0
    public var time: Float = 0
    public var paws: [V3] = [V3(0.72,0,0.35),V3(0.72,0,-0.35),
                             V3(-0.78,0,0.37),V3(-0.78,0,-0.37)]
    public var pawAngles = [Float](repeating: 0, count: 4)
    public var toePitch = [Float](repeating: 0, count: 4)
    public init() {}
}

/// dog and target are measured in frame-height units from the top-left;
/// scale is the image height of one model unit as a fraction of frame height.
public struct Shot {
    public var pose = DogPose()
    public var dog = V2(0.89,0.825)
    public var scale: Float = 0.268
    public var elevation: Float = 0.275
    public var target: V2? = nil
    public var marker: Float = 0
    public var pulse: Float = 0
    public var groundOffset = V2.zero
    public var compact = false
    public var backdrop: Float = 0
    public init() {}

    func uniforms(width: Int, height: Int, quality: Int) -> [V4] {
        let h = Float(height), w = Float(width), k = scale*h
        let p = pose
        let head = basis(yaw: p.headYaw, pitch: p.headPitch, roll: p.headRoll)
        let torso = basis(yaw: 0,pitch: p.spinePitch,roll: 0)
        var u: [V4] = [
            V4(w,h,k,Float(quality)),
            V4(dog*h,cos(p.heading),sin(p.heading)),
            V4(sin(elevation),cos(elevation),p.time,compact ? 1 : 0),
            V4(p.torso,p.breath), V4(cos(p.spinePitch),sin(p.spinePitch),p.stretch,backdrop),
            V4(p.head,p.blink),
            V4(head[0],p.smile), V4(head[1],p.gaze.x), V4(head[2],p.gaze.y),
            V4(p.earLeft,p.earRight), V4(p.tailYaw,p.tailPitch,p.pendantSwing,0),
            V4((target ?? V2(-3,-3))*h,marker,pulse), V4(groundOffset,0,0)
        ]
        // Conservative bounding spheres keep empty background out of the
        // expensive field evaluation. These move with the rig during a bound.
        var bounds = [V4]()
        for i in 0..<4 {
            let front = i < 2
            let side: Float = i%2 == 0 ? 1 : -1
            let paw = p.paws[i]
            let hip = p.torso + torso * V3((front ? 0.65 : -0.76)*p.stretch,front ? 0.016 : -0.038,(front ? 0.325 : 0.36)*side)
            let ankle = paw + V3(-0.04,0.162,0)
            let v = ankle-hip
            let flex = sqrt(max(0.012,0.855*0.855-dot(v,v)))
            var joint = hip + v * (front ? 0.55 : 0.47)
            joint.x += (front ? -0.275 : 0.39)*flex
            joint.y += (front ? -0.08 : 0.11) * flex * v.x
            let hock = mix(joint,ankle,t:0.63) - V3(front ? 0 : flex*0.355,0,0)
            let anchor = (ankle+joint)*0.5
            let radius = max(length(anchor-joint)+0.30,length(anchor-hip)+(front ? 0.20 : 0.32))
            bounds.append(V4(anchor,radius))
            u += [V4(hip,cos(p.pawAngles[i])), V4(joint,sin(p.pawAngles[i])),
                  V4(hock,cos(p.toePitch[i])),V4(paw,sin(p.toePitch[i]))]
        }
        bounds.append(V4(p.torso + torso*V3(-0.79*p.stretch,0.0,0),0.80))
        bounds.append(V4(p.torso,0.81))
        bounds.append(V4(p.torso + torso*V3(0.69*p.stretch,0.04,0),0.84))
        bounds.append(V4(p.head+head*V3(0.121,-0.081,0),0.970))
        for side:Float in [1,-1] {
            let ear = side>0 ? p.earLeft : p.earRight
            let axis = V3(-0.162-ear.x,1,side*(0.49+ear.y))
            let center = V3(-0.094,0.388,side*0.485)+axis*0.229
            let reach = max(length(axis)*0.41+0.156,length(axis)*0.229+0.414)
            bounds.append(V4(p.head+head*(center*1.056),reach*1.056))
        }
        bounds.append(V4(p.torso+torso*V3(-1.48*p.stretch,0.432,0),0.836))
        u += bounds
        return u
    }
}
private extension SIMD4 where Scalar == Float {
    init(_ a: V2, _ b: Float, _ c: Float) { self.init(a.x,a.y,b,c) }
    init(_ a: V2, _ b: V2) { self.init(a.x,a.y,b.x,b.y) }
}
