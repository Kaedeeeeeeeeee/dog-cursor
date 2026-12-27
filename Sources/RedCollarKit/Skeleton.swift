import Foundation
import simd
import WheatKit

typealias F4 = SIMD4<Float>
typealias M3 = simd_float3x3
typealias M4 = simd_float4x4
let tau = Float.pi * 2

@inline(__always) func limit(_ x: Float, _ lo: Float = 0, _ hi: Float = 1) -> Float {
    min(max(x, lo), hi)
}
@inline(__always) func smooth(_ lo: Float, _ hi: Float, _ x: Float) -> Float {
    let t = limit((x - lo) / (hi - lo))
    return t * t * (3 - 2 * t)
}
@inline(__always) func lerp(_ a: Float, _ b: Float, _ u: Float) -> Float { a + u * (b - a) }
@inline(__always) func lerp(_ a: V3, _ b: V3, _ u: Float) -> V3 { a + u * (b - a) }
@inline(__always) func unit(_ x: V3, _ fallback: V3 = V3(0,1,0)) -> V3 {
    length_squared(x) > 1e-12 ? normalize(x) : fallback
}
func rotate2(_ p: V2, _ angle: Float) -> V2 {
    V2(p.x*cos(angle)-p.y*sin(angle), p.x*sin(angle)+p.y*cos(angle))
}
func axes(_ yaw: Float = 0, _ pitch: Float = 0, _ roll: Float = 0) -> M3 {
    let forward = V3(cos(yaw)*cos(pitch), sin(pitch), sin(yaw)*cos(pitch))
    let right = V3(-sin(yaw), 0, cos(yaw))
    let up = cross(right, forward)
    return M3(columns: (forward, up*cos(roll) + right*sin(roll), right*cos(roll) - up*sin(roll)))
}
func transform(_ axes: M3, _ p: V3, _ home: V3) -> M4 {
    M4(columns: (F4(axes[0],0), F4(axes[1],0), F4(axes[2],0), F4(p - axes*home,1)))
}
struct Weights {
    var a: Int
    var b: Int
    var t: Float
    init(_ a: Int, _ b: Int? = nil, _ t: Float = 0) {
        self.a = a
        self.b = b ?? a
        self.t = t
    }
}

enum Bone {
    static let trunk = 0, head = 1, left = 2, right = 3, collar = 4, strap = 5
    static func limb(_ index: Int) -> Int { 6 + index*4 }
    static let tail = 22, tailLinks = 14
    static let count = tail + tailLinks + 1
}

/// Absolute bind coordinates use Wheat's +X forward, +Y up and ±Z lateral convention.
/// The skull, chin, brisket and elbow are all higher than Wheat's. The original
/// motor supplies world contacts. One uniform rescaling preserves planted feet
/// during turns, with a longer stride in the new skeleton's units.
public struct Companion {
    static let stride: Float = 1.15
    static let trunk = V3(0,1.37,0)
    static let skull = V3(1.106,2.438,0)
    static let collar = V3(0.889,1.792,0)
    static let collarAxes = axes(0,-0.493)
    static let tailBase = V3(-1.227,1.583,0)
    static let tailLength: Float = 1.548
    static let homes = Motion.sockets.map { V3($0.x*stride,0,$0.y*stride) }

    public var heading: Float = .pi/2
    public var yaw: Float = 0
    public var pitch: Float = 0.06
    public var roll: Float = 0.16
    public var head = skull
    public var body = trunk
    public var spine: Float = 0
    public var bend: Float = 0
    public var breathing: Float = 0
    public var lengthScale: Float = 1
    public var ears = [V2.zero,V2.zero]
    public var blink: Float = 0
    /// Cheek and lip-corner pull, independent of the eye-tracking target.
    public var smile: Float = 0.17
    /// Horizontal rotation towards +Z and vertical rotation up.
    public var glance = V2.zero
    public var wag: Float = 0.25
    public var wagLag: Float = -0.4
    public var plume: Float = 0.4
    public var swing: Float = 0
    public var paws = homes
    var reclining = false
    var sitting = false
    // Distance between the sitting and standing contact sets. The toe pad,
    // elbow and wrist have separate trajectories when he reaches out.
    var rise: Float = 0
    var pawLift: Float = 0
    var weightOnHaunches: Float { sitting ? 1-rise : 0 }
    var pawTurns = [Float](repeating:0,count:4)
    var toes = [Float](repeating:0,count:4)
    var actionLegs: ActiveLegs?
    var jaw: Float = 0
    var bow: Float = 0

    public init() {}
    public init(_ motion: Motion, listen: Float = 0) {
        let p = motion.pose
        let moving = smooth(0.12,1.80,motion.speed)
        let sprint = smooth(3.2,7.1,motion.speed)
        let curve = motion.turnRate / 5.83
        let breath = p.breath
        let interest = listen * (1-moving)
        let t = p.time * tau
        let inquisitive = smooth(0.36,0.88,cos(t/6 - 0.24)) - 0.63*smooth(0.41,0.96,-cos(t/6 - 0.24))
        heading = p.heading
        spine = p.spinePitch * 0.86
        bend = 0.072*curve
        breathing = breath
        lengthScale = p.stretch
        body = Self.trunk + V3(p.torso.x, (p.torso.y-0.936)*1.07, p.torso.z)
        yaw = p.headYaw * (1.02 + 0.11*interest)
        pitch = p.headPitch * 0.92 - 0.039 + 0.042*interest
        roll = limit(p.headRoll*0.68 + 0.185*interest*inquisitive + 0.05*curve,-0.34,0.34)
        let bob = p.head.y - p.torso.y - 0.665
        head = body + V3(0.818*p.stretch + 0.288*cos(yaw) + 0.118*sprint,
                         1.068 + 1.17*bob - 0.13*sprint + 0.026*interest,
                         0.315*sin(yaw) + 0.046*curve)
        ears = [p.earLeft,p.earRight]
        blink = p.blink
        smile = limit(0.138+0.301*interest+0.196*moving+0.147*sin(t/3))
        let sideEye = 0.59*sin(t/4 + 1.25) * interest
        glance = V2(limit(0.96*p.gaze.y + 0.23*curve + sideEye,-1,1),
                    limit(0.82*p.gaze.x + 0.17*interest + 0.069*cos(t*5/12),-1,1))
        wag = p.tailYaw*0.62
        wagLag = -0.50*cos(t*25/12 + 0.30*sin(t/3))*(1-0.48*sprint)
        plume = p.tailPitch - 0.10 - 0.19*sprint
        swing = p.pendantSwing
        for i in 0..<4 {
            let paw = p.paws[i]
            paws[i] = V3(paw.x*Self.stride, paw.y*1.21, paw.z*Self.stride)
            pawTurns[i] = p.pawAngles[i]
            toes[i] = p.toePitch[i]
        }
    }

    /// A second set of contact points for the side-lying portrait. Individual
    /// paws and elbows tuck around the breastbone while the head stays alert.
    static func resting() -> Companion {
        var p = Companion()
        p.reclining = true
        p.heading = 0.514
        p.yaw = 1.277
        p.pitch = 0.654
        p.roll = -0.413
        p.bend = -1.136
        p.body = V3(0,0.436,0)
        p.head = V3(1.497,1.021,0.146)
        p.ears = [V2(0.34,0.066),V2(-0.21,0.05)]
        p.glance = V2(0.169,0.098)
        p.paws = [V3(0.149,0.089,1.515),V3(0.379,0.00,1.409),
                  V3(-1.136,0.012,1.319),V3(-0.734,0.0,0.586)]
        p.pawTurns = [1.977,2.851,1.926,2.25]
        return p
    }

    // From above the front feet sit at different depths. Keep this
    // asymmetry in the stance, including the splayed right forefoot.
    static func seated() -> Companion {
        var p = Companion()
        p.sitting = true
        p.heading = 1.469
        p.spine = 0.724
        p.pitch = 0.306
        p.yaw = 0.119
        p.roll = 0.192
        p.lengthScale = 0.943
        p.body = V3(0,0.891,0)
        p.head = V3(0.725,2.377,0.020)
        p.paws = [V3(1.217,0,0.514),V3(0.869,0,-0.937),
                  V3(-0.142,0,0.443),V3(-0.262,0,-0.561)]
        p.pawTurns = [0.152,-0.54,0.146,-0.302]
        p.glance = V2(0.03,0.202)
        return p
    }

    /// Digitigrade chains. Bend pole points caudally at the elbow and
    /// cranially at the stifle. The hock stays behind the rear toes.
    func joints(_ i: Int) -> [V3] {
        let front = i < 2
        let sign: Float = i%2 == 0 ? 1 : -1
        var root = body + axes(0,spine,bend) * V3((front ? 0.797 : -0.816)*lengthScale,
                                                   front ? 0.041 : 0.018, (front ? 0.315 : 0.292)*sign)
        let paw = paws[i]
        let foot = axes(pawTurns[i],toes[i],0)
        let ankle = paw + V3(0,0.114,0) + foot * V3(-0.05,0.034,0)
        if sitting {
            var knees = [V3(0.570,0.808,0.418),V3(0.506,0.790,-0.439),
                         V3(-0.035,0.288,0.447),V3(-0.191,0.261,-0.495)]
            var wrists = [V3(0.957,0.307,0.468),V3(0.718,0.287,-0.802),
                          V3(-0.542,0.106,0.449),V3(-0.631,0.115,-0.486)]
            // Keep the support wrist over the pad when the stance narrows.
            if i==1 && paw.z > -0.90 {
                let tucked = smooth(-0.90,-0.62,paw.z)
                knees[i] = lerp(knees[i],V3(0.553,0.807,-0.419),tucked)
                wrists[i] = lerp(wrists[i],V3(0.817,0.307,-0.543),tucked)
            }
            if pawLift>0 && i==0 {
                let tuck = 4*pawLift*(1-pawLift)
                knees[i] = lerp(knees[i],V3(0.865,1.016,0.497),pawLift) + V3(-0.087,0.028,0.04)*tuck
                wrists[i] = lerp(wrists[i],V3(1.438,1.068,0.564),pawLift) + V3(0.036,0.093,0.028)*tuck
            }
            if rise>0 {
                var standing = self
                standing.sitting = false
                let chain = standing.joints(i)
                knees[i] = lerp(knees[i],chain[1],rise)
                wrists[i] = lerp(wrists[i],chain[2],rise)
            }
            return [root,knees[i],wrists[i],ankle,paw]
        }
        if reclining {
            if i == 0 { root += V3(-0.122,0.055,0.126) }
            let knees: [V3] = [V3(0.411,0.644,0.651),V3(0.849,0.154,0.482),
                               V3(-0.572,0.521,0.401),V3(-0.56,0.164,0.344)]
            let wrists: [V3] = [V3(0.302,0.269,1.234),V3(0.698,0.119,1.299),
                                V3(-0.914,0.214,0.952),V3(-0.897,0.122,0.698)]
            return [root,knees[i],wrists[i],ankle,paw]
        }
        if let legs = actionLegs {
            return legs.solve(i,root:root,ankle:ankle,paw:paw)
        }
        let back = front ? Float(0.047) : Float(0.145)
        let fold = smooth(0.025,0.27,paw.y)
        let travel = paw.x - Self.homes[i].x
        let hock = ankle + V3(-back*(1+0.42*fold) - travel*(front ? 0.137 : 0.192),
                              (front ? 0.186 : 0.273) - 0.052*fold, -0.026*sign)
        let axis = hock-root
        let pole = V3(front ? -1 : 1,0,0.056*sign)
        let flexion = unit(pole - axis*dot(pole,axis)/max(0.001,length_squared(axis)))
        let half: Float = front ? 0.587 : 0.589
        let height = sqrt(max(0.0006,half*half - length_squared(axis)*0.25))
        let bendAmount = (front ? 0.032+0.461*height : 0.094+0.344*height)
        let knee = root + (front ? 0.467 : 0.519)*axis + flexion*bendAmount
        return [root,knee,hock,ankle,paw]
    }

    func skin(model: PortraitModel = .redCollar) -> [M4] {
        var palette = Array(repeating:matrix_identity_float4x4,count:Bone.count)
        var torso = axes(0,spine,bend)
        torso[0] *= lengthScale
        torso[1] *= 1+breathing*0.76
        torso[2] *= 1+breathing*0.51
        palette[Bone.trunk] = transform(torso,body,Self.trunk)
        let face = axes(yaw,pitch,roll)
        // Resize only the head in its own coordinates. The cervical blend,
        // roots of the ears and each strand use this same socket transform.
        let size = M3(diagonal:model.cranium)
        let attachment = head + face*model.offset
        palette[Bone.head] = transform(face*size,attachment,Self.skull)
        for side in 0..<2 {
            let sign: Float = side == 0 ? 1 : -1
            let pivot = V3(-0.071,0.386,0.301*sign)
            let motion = ears[side]
            let flop = axes(sign*motion.x*0.32, -0.19*motion.x,
                            sign*(motion.y*0.86 + 0.35*motion.x))
            palette[Bone.left+side] = transform(face*flop*size,attachment+face*(size*pivot),Self.skull+pivot)
        }
        var neck = body + (head-body)*0.40 + V3(0.445,-0.005,0)
        var collarRot = axes(0.32*yaw,spine*0.65 + pitch*0.14,roll*0.13)
        if sitting {
            let lower = V3(0.621,1.747,-0.006)+(head-V3(0.725,2.377,0.020))*0.40
            neck = lerp(lower,neck,rise)
            let basePitch = lerp(0.268+pitch*0.127,spine*0.65 + pitch*0.14,rise)
            collarRot = axes((0.31+0.01*rise)*yaw,basePitch,(0.153-0.023*rise)*roll)
        }
        if reclining {
            neck = V3(1.045,0.692,0.206)
            let up = unit(head-V3(0.572,0.47,-0.097))
            let across = unit(cross(V3(0,0.081,1),up))
            let rotation = M3(columns:(cross(up,across),up,across))
            collarRot = rotation * Self.collarAxes.transpose
        }
        if bow>0 {
            let low = head + V3(-0.504,0.018,-0.45*head.z)
            neck = lerp(neck,low,bow)
            collarRot = axes(0.32*yaw,lerp(spine*0.65+pitch*0.14,-1.07,bow),roll*0.13)
        }
        palette[Bone.collar] = transform(collarRot,neck,Self.collar)
        let slide = Self.collarAxes * V3(0.399,0,-0.184)
        let loose = axes(-0.13*swing,0.095*swing,0.244*swing)
        palette[Bone.strap] = transform(collarRot*loose,neck+collarRot*slide,Self.collar+slide)
        for i in 0..<4 {
            let offsets = Self.bindChains[i]
            let j = joints(i)
            for k in 0..<3 {
                let s = offsets[k+1]-offsets[k]
                let v = j[k+1]-j[k]
                let rot = M3(simd_quatf(from:unit(s),to:unit(v)))
                var matrix = rot
                // Scale only along each link. Its distal endpoint then coincides
                // with the following link even under a large stride.
                for a in 0..<3 { matrix[a] += (v-rot*s)*(s[a]/length_squared(s)) }
                palette[Bone.limb(i)+k] = transform(matrix,j[k],offsets[k])
            }
            let lift = V3(0,0.114,0)
            palette[Bone.limb(i)+3] = transform(axes(pawTurns[i],toes[i]),paws[i]+lift,offsets[4]+lift)
        }

        let unitLength = Self.tailLength/Float(Bone.tailLinks)
        var base = body + torso*(Self.tailBase-Self.trunk)
        var tangent = V3.zero
        for link in 0...Bone.tailLinks {
            let u = Float(link)/Float(Bone.tailLinks)
            let angle = reclining ? 0.307+2.175*u : (0.67+0.32*u)*wag*cos(1.36*u) + wagLag*sin(u*1.36) + 0.13*u
            let pitch = reclining ? -0.462+0.462*smooth(0.07,0.753,u) : plume + 0.271 - 1.686*u + 0.093*sin(u*tau-0.5)
            let sweep = sitting ? lerp(1.046 + 1.907*u + 0.133*u*wagLag,angle,rise) : angle
            let rise = sitting ? lerp(-0.322+0.319*smooth(0,0.604,u),pitch,self.rise) : pitch
            let direction = unit(V3(-cos(sweep)*cos(rise),sin(rise),sin(sweep)*cos(rise)))
            if link>0 { base += unit(tangent+direction)*unitLength }
            tangent = direction
            let lateral = V3(sin(sweep),0,cos(sweep))
            let frame = M3(columns:(-direction,cross(lateral,-direction),lateral))
            palette[Bone.tail+link] = transform(frame,base,Self.tailBase - V3(Self.tailLength*u,0,0))
        }
        return palette
    }
    static let bindChains = (0..<4).map { Companion().joints($0) }
}

/// Camera focus and scale are independent of the pose, allowing inspection
/// from any angle without moving an individual limb or a single strand.
public struct PortraitFrame {
    public var actor = Companion()
    public var focus = V3(0,1.46,0)
    public var elevation: Float = 0.135
    public var focalLength: Float = 10
    public var scale: Float = 0.241
    public var anchor = V2(0.5,0.5)
    var ball: TennisBall?
    var cursorOnly: Float = 0
    public var cursor: V2?
    public var cursorOpacity: Float = 1
    public var ground: V2?
    public var pulse: Float = 0
    public var compact = false
    public var icon = false
    var desktop = false
    public init() {}

    public static func study(_ view: String) -> Self {
        var s = Self()
        s.focus = Companion.skull + V3(0.10,-0.183,0)
        s.focalLength = 4.7
        s.scale = 0.49
        s.elevation = 0.113
        switch view {
        case "front", "icon":
            s.actor.heading = .pi/2 + 0.035
            s.actor.pitch = 0.104
            s.actor.roll = 0.196
            s.actor.glance = V2(0.06,0.11)
            s.icon = view == "icon"
        case "rest":
            s = Self()
            s.actor = .resting()
            s.focus = V3(0.309,0.477,0.528)
            s.elevation = 0.714
            s.scale = 0.281
            s.focalLength = 7.09
        case "sit":
            s = Self()
            s.actor = .seated()
            s.focus = V3(0.648,1.426,0.064)
            s.elevation = 0.367
            s.scale = 0.252
            s.focalLength = 4.55
        case "chest":
            s = Self()
            s.actor.heading = 1.59
            s.actor.roll = 0.171
            s.actor.pitch = 0.115
            s.actor.glance = V2(0.02,0.03)
            s.focus.x = 0.0
            s.scale = 0.265
        case "side":
            s.actor.heading = .pi - 0.016
            s.actor.roll = 0.021
            s.actor.pitch = -0.009
            s.actor.glance = V2(0.42,0.095)
            s.focus.x += 0.025
            s.elevation = 0.031
        case "glance":
            s.actor.heading = 2.72
            s.actor.yaw = -0.079
            s.actor.roll = 0.05
            s.actor.pitch = -0.068
            s.actor.glance = V2(0.98,0.13)
            s.focus.x += 0.046
            s.elevation = 0.11
        case "three":
            s.actor.heading = 2.389
            s.actor.yaw = -0.235
            s.actor.pitch = 0.097
            s.actor.roll = -0.112
            s.actor.glance = V2(-0.28,0.09)
        default:
            s = Self()
            s.actor.heading = 0.449
            s.actor.yaw = 0.862
            s.actor.roll = 0.167
            s.actor.pitch = 0.126
            s.actor.glance = V2(0.367,0.087)
            s.focus.x = -0.290
            s.actor.wag = -0.17
            s.actor.wagLag = 0.32
            s.actor.paws[1].x -= 0.161
            s.actor.paws[3].x -= 0.14
        }
        return s
    }
}
