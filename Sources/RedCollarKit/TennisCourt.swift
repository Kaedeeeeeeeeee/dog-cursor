import Foundation
import simd
import WheatKit

/// X/Z are in physical coat units throughout play. The long lens uses an
/// orthographic projection, so an AppKit point can be unprojected exactly.
struct TennisCourt: Equatable {
    let size: V2
    let compact: Bool
    static let angle: Float = 0.256
    static let focus: Float = 1.518
    var k: Float { compact ? Showcase.compactPoints : min(size.y/6.458,size.x/11.48) }
    var extent: V2 {
        let room = size/(2*k)
        return V2(max(0.84,room.x-3.01),max(0.73,(room.y-2.213)/sin(Self.angle)))
    }
    var limits: F4 {
        let e = extent/Companion.stride
        return F4(-e.x,-e.y,e.x,e.y)
    }
    var ceiling: Float { size.y*0.5/k+Self.focus-0.343 }

    func confine(_ point: V2) -> V2 { simd_clamp(point,-extent,extent) }
    func project(_ point: V3) -> V2 {
        let offset = point.z*sin(Self.angle)+(Self.focus-point.y)*cos(Self.angle)
        return size*0.5+k*V2(point.x,offset)
    }
    func unproject(_ point: V2) -> V3 {
        let q = (point-0.5*size)/k
        let co=cos(Self.angle), si=sin(Self.angle)
        let ideal = limit(0.783+0.912*q.y,-extent.y,extent.y)
        let floor = (q.y-(Self.focus-TennisBall.radius)*co)/si
        let z = max(ideal,floor)
        return V3(q.x,max(TennisBall.radius,Self.focus+(z*si-q.y)/co),z)
    }

    /// Keep a newly picked-up ball in front of the model even if the
    /// initial screen point covered a hair, the nose or the tail.
    func inHand(_ point: V2, root: V2) -> V3 {
        var p=unproject(point)
        let front=root.y+0.851
        if p.z<front && abs(p.x-root.x)<3.0 {
            p.y += (front-p.z)*tan(Self.angle)
            p.z=front
        }
        return p
    }

    /// Bound the landing zone by the dog's reachable disc, including corners.
    func landing(_ point: V2) -> V2 {
        let q=(point-0.5*size)/k
        let depth = (q.y-(Self.focus-TennisBall.radius)*cos(Self.angle))/sin(Self.angle)
        let candidate = V2(q.x,limit(depth,-extent.y-0.41,extent.y+0.41))
        return playable(candidate)
    }
    func playable(_ point: V2) -> V2 {
        let origin = confine(point)
        let d = point-origin
        return origin + d*min(1,Approach.reach*0.984/max(length(d),0.0001))
    }

    func frame(_ actor: Companion, at root: V2) -> PortraitFrame {
        var f=PortraitFrame()
        f.actor=actor
        f.compact=compact
        f.scale=k/size.y
        f.focalLength=4096
        f.focus=V3(0,Self.focus,0)
        f.anchor=project(raised(root,Self.focus))/size
        f.elevation=Self.angle
        f.ground=root
        return f
    }
}

/// Pick a reachable standing point and a final approach bearing. Searching
/// the circle avoids snapping the muzzle sideways when a corner is targeted.
struct Approach {
    static let reach: Float = 1.887
    var stop: V2
    let bearing: Float
    var contact: V2

    init(_ goal: V2, from root: V2, facing heading: Float, court: TennisCourt) {
        let point = court.playable(goal)
        let diff = point-root
        let a = length(diff)>0.01 ? atan2(diff.y,diff.x) : heading
        let e = court.extent
        var best = Float.infinity
        var chosen = a
        var destination = court.confine(point-Self.reach*forward2(a))
        for j in 0..<256 {
            let phi = a+Float(j)*tau/256
            let position = point-Self.reach*forward2(phi)
            if abs(position.x)>e.x || abs(position.y)>e.y { continue }
            let line = position-root
            let d = length(line)
            let approach = d>0.078 ? atan2(line.y,line.x) : phi
            let turn = abs(shortest(phi-approach))+0.384*abs(shortest(approach-heading))
            let cost = d+turn*0.445+abs(shortest(phi-a))*0.217
            if cost<best { best=cost; chosen=phi; destination=position }
            if j==0 && length(diff)>Self.reach+0.09 { break }
        }
        bearing=shortest(chosen)
        stop=destination
        contact=destination+Self.reach*forward2(bearing)
    }
}

/// A ballistic first flight, two decreasing rebounds and a short rolling
/// finish. Height and horizontal velocity are continuous between impacts.
struct Toss {
    var start: V3
    var end: V2
    let duration: Float
    let rise: Float
    let first: Float
    let second: Float
    let fall: Float
    let impact: Float
    let remaining: Float
    let spin: Float
    let rolling: Float

    init(start: V3, end: V2, court: TennisCourt, throwing: Bool, tap: Bool = false) {
        self.start=start
        self.end=end
        let distance=length(end-plane(start))
        let clearance=max(0,start.y-TennisBall.radius)
        let g: Float = tap ? 15.8 : 17.9+min(24,0.46*distance)
        fall=g
        let room=max(0,court.ceiling-max(0,-start.z)*tan(TennisCourt.angle)-start.y)
        let apex:Float = tap ? 0.078 : throwing ? min(1.185+distance*0.091,2.16) : 0.084
        rise=sqrt(2*g*min(room,apex))
        impact=sqrt(rise*rise+2*g*clearance)
        duration=(rise+impact)/g
        let rebound=min(impact*(tap ? 0.30:0.393),4.591)
        first=2*rebound/g
        second=first*(tap ? 0.31:0.415)
        rolling=tap ? 0.22:0.317
        remaining=first+second+rolling
        spin=distance*(end.x>=start.x ? -1:1)/TennisBall.radius
    }

    var span: Float { duration+remaining }
    func sample(_ seconds: Float) -> (point: V3, rotation: Float, impact: Float) {
        let age=limit(seconds,0,span)
        let t=age-duration
        let r=TennisBall.radius
        let y:Float
        if t<0 { y=start.y+rise*age-0.5*fall*age*age }
        else if t<first { y=r+0.5*fall*t*(first-t) }
        else if t<first+second { y=r+0.5*fall*(t-first)*(first+second-t) }
        else { y=r }
        // The first contact loses tangential momentum to the floor. The
        // remaining rolling velocity falls linearly to zero.
        let drag: Float = 0.324
        let rest=max(0,t)
        let a=age<=duration ? age : duration+drag*rest*(1-0.5*rest/remaining)
        let progress=limit(a/max(0.001,duration+drag*remaining*0.5))
        let xy=plane(start)+(end-plane(start))*progress
        var pulse: Float=0
        for (index,mark) in [Float(0),first,first+second].enumerated() where t>=mark {
            pulse=max(pulse,smooth(0.24,0,t-mark)*(1-0.287*Float(index)))
        }
        return (raised(xy,max(y,r)),spin*progress*(1-0.69*smooth(2.6,10,length(end-plane(start)))),pulse)
    }
}

/// AppKit uses point sizes. The Metal cursor and hand-off animation share
/// the opaque radius so pressing a ball never changes its size or centre.
public enum TennisPointer {
    public static let full=34, small=16, target=22
    static let fill:Float=0.419
}

struct TennisBall {
    static let radius: Float = 0.177
    /// World-aligned offset from the dog, in front of or behind him.
    var point: V3
    var spin: Float = 0
    var scale: Float = 1
    var impact: Float = 0
    var mark: V2?
    var guide = [V3]()
    var highlight: Float = 0
    var held = false
}

extension Companion {
    // Same attachment frame as the skinned muzzle. Motion of the head or
    // ears never needs to be approximated by a screen-space ball offset.
    var mouth: V3 {
        let model=PortraitModel.tennis
        let grip = V3(0.754,-0.606,0)
        return head+axes(yaw,pitch,roll)*(model.offset+model.cranium*grip)
    }
    func mouthPosition(at root: V2) -> V3 {
        raised(root+rotate2(plane(mouth),heading),mouth.y)
    }
}

public enum Rally: String {
    case watching = "看球"
    case aiming = "瞄准"
    case chasing = "追球"
    case springing = "扑球"
    case carrying = "叼回来"
    case giving = "放下"
    case pleased = "再来一次"
    case handoff = "接球"
}
