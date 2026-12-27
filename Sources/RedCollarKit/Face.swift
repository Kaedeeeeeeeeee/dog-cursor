import Foundation
import simd
import WheatKit

/// Longitudinal sections measured from the eye line, in skull space.
/// Each row carries x, crown, widest height, half-width, jaw, lower cheek fullness.
struct Face {
    let doudou: Bool
    var bridgeReduction: Float { doudou ? 0.054 : 0 }
    typealias Section = SIMD8<Float>
    static let shape: [Section] = [
        Section(-0.560,-0.071,-0.082,0.012,-0.095,0.0,0,0),
        Section(-0.527, 0.152,-0.085,0.196,-0.288,0.0,0,0),
        Section(-0.421, 0.331,-0.080,0.348,-0.431,0.0,0,0),
        Section(-0.265, 0.437,-0.069,0.433,-0.531,0.0,0,0),
        Section(-0.112, 0.484,-0.063,0.471,-0.565,0.0,0,0),
        Section( 0.028, 0.475,-0.074,0.463,-0.622,0.0,0,0),
        Section( 0.148, 0.425,-0.108,0.437,-0.666,0.0,0,0),
        Section( 0.228, 0.347,-0.127,0.405,-0.677,0.0,0,0),
        Section( 0.298, 0.253,-0.151,0.360,-0.679,0.02,0,0),
        Section( 0.352, 0.148,-0.175,0.318,-0.678,0.03,0,0),
        Section( 0.394, 0.044,-0.194,0.284,-0.659,0.04,0,0),
        Section( 0.426,-0.041,-0.232,0.258,-0.649,0.05,0,0),
        Section( 0.483,-0.099,-0.266,0.235,-0.635,0.09,0,0),
        Section( 0.578,-0.144,-0.305,0.207,-0.610,0.12,0,0),
        Section( 0.670,-0.189,-0.338,0.186,-0.596,0.13,0,0),
        Section( 0.742,-0.221,-0.360,0.161,-0.569,0.13,0,0),
        Section( 0.793,-0.255,-0.365,0.129,-0.537,0.13,0,0),
        Section( 0.826,-0.298,-0.373,0.088,-0.493,0.07,0,0),
        Section( 0.842,-0.335,-0.379,0.046,-0.453,0.07,0,0),
        Section( 0.846,-0.386,-0.396,0.004,-0.407,0.0,0,0)
    ]

    func smile(_ x: Float, _ z: Float) -> Float {
        if doudou {
            let dimple = 0.076*smooth(0.643,0.397,x)
            let corner = 0.013*smooth(0.071,0.159,abs(z))
            return -0.497 + dimple + corner + 0.008*smooth(0.655,0.792,x)
                - 0.006*smooth(0.032,0,abs(z))
        }
        return -0.519 + 0.083*smooth(0.699,0.403,x) + 0.011*smooth(0.749,0.838,x)
            - 0.007*smooth(0.134,0,abs(z))
    }
    // The orbit is cut into the skull, allowing a round eyeball with an
    // upright aperture even where the brow turns sharply into the muzzle.
    func orbit(_ sign: Float) -> (center: V3, outward: V3, across: V3, up: V3) {
        if doudou {
            let normal = unit(V3(0.862,0.051,0.507*sign))
            let tangent = unit(V3(-0.507,0,0.862*sign))
            return (V3(0.348,-0.007+0.003*sign,0.232*sign),normal,tangent,cross(tangent,normal)*sign)
        }
        let outward = unit(V3(0.814,0.056,0.581*sign))
        let across = unit(V3(-0.581,0,0.814*sign))
        return (V3(0.349,0.003*sign,0.255*sign),outward,across,cross(across,outward)*sign)
    }
    func vertex(_ u: Float, _ angle: Float) -> V3 {
        let r = spline(Self.shape,u)
        let c = cos(angle)
        var y = r[2] + (c>0 ? r[1]-r[2] : r[2]-r[4])*c
        var z = r[3]*sin(angle)*(1+r[5]*max(0,-c))
        var x = r[0]
        let cheek = smooth(-0.30,0.08,x)*smooth(0.44,0.20,x)
        z *= 1 + cheek*0.073*exp(-pow((y+0.236)/0.155,2))
        let arch = exp(-pow((abs(z)-0.161)/0.109,2)-pow((y-0.138)/0.111,2))
        x += (doudou ? 0.017 : 0.033)*arch*smooth(0.15,0.31,x)
        if doudou {
            // Reduce the stop-to-nose distance while retaining cheek volume
            // behind it. A shallower brow leaves the eye clear when he dips.
            x -= bridgeReduction*smooth(0.373,0.826,x)
            let chin = smooth(-0.212,-0.627,y)
            let pad = smooth(0.343,0.569,x)*smooth(0.806,0.668,x)
            y += 0.025*chin + 0.017*pad*smooth(-0.327,-0.135,y)
            z *= 1-0.064*chin+0.027*pad-0.027*cheek
        }
        if x>0.34 {
            y -= 0.030*smooth(0.443,0.736,x)*smooth(-0.322,-0.545,y)
            let seam = y-smile(x,z)
            let mouth = smooth(0.354,0.472,x)
            let fold = exp(-pow(seam/0.024,2))*mouth
            z *= 1-0.135*fold - 0.106*mouth*smooth(0.016,-0.045,seam)
            x -= 0.013*fold
            x -= 0.010*smooth(0.71,0.818,x)*exp(-pow(z/0.021,2))
            y -= 0.007*exp(-pow(z/0.037,2))*smooth(0.54,0.78,x)
        }
        var p = V3(x,y,z)
        if x>0.094 && abs(y)<0.21 {
            let o = orbit(z<0 ? -1:1)
            let local = p-o.center
            let radial = length(V2(dot(local,o.across)/(doudou ? 0.086 : 0.080),dot(local,o.up)/(doudou ? 0.074 : 0.068)))
            let sink = (dot(local,o.outward)+0.013)*smooth(1.83,0.98,radial)
            p -= o.outward*sink
        }
        return p
    }

    func eyeMetric(_ p: V3) -> Float {
        let side: Float = p.z >= 0 ? 1 : -1
        let dz = abs(p.z)-(doudou ? 0.232 : 0.252)
        let dy = p.y-0.083*dz-0.002*side+(doudou ? 0.008 : 0)
        return length(V2(dz/0.070,dy/0.068))
    }

    func groom(_ point: Site) -> Coat {
        let p = point.p-Companion.skull
        let x = p.x, y = p.y, z = abs(p.z)
        let sign = limit(p.z/0.084,-1,1)
        let eye = eyeMetric(p)
        let taper = smooth(0.36,0.846,x)
        let earShadow = smooth(0.241,-0.02,x)*smooth(0.248,0.45,z)
        let cheek = smooth(0.366,0.011,x) * smooth(0.11,-0.184,y)
        let muzzle = smooth(0.405,0.655,x)
        let blackFur = black * (1.02 - 0.33*earShadow + 0.07*sin(33*z+8*y))
        // Two isolated pale flames, each rising from the inner canthus.
        let dz = z - (doudou ? 0.131 : 0.139) - sign*0.006
        let by = doudou ? y-0.113-0.127*dz+1.86*dz*dz+sign*0.003 : y-0.114-0.265*dz+sign*0.003
        let breadth = doudou ? 0.087+0.014*limit(by/0.088,-1,1) : 0.095+0.023*limit(by/0.092,-1,1)
        let brow = length(V2(dz/breadth,by/(doudou ? 0.073 : 0.086)))
        let stripe = smooth(1.095,0.865,brow)*smooth(0.143,0.254,x)
        let pepper = 0.005*sin(42*z+19*x)+0.004*cos(107*y+39*z)
        // The mask scoops under each eye, then turns up into a light stripe
        // just ahead of the ear. The central bridge stays almost pitch black.
        let templeMark = 0.247*smooth(0.286,0.118,x) - 0.183*smooth(0.043,-0.213,x)
        let border = -0.217 + 0.095*smooth(0.305,0.117,z) + templeMark + pepper
        let blade = smooth(0.029,-0.019,y-border)
        let cheekPatch = blade*(doudou ? smooth(-0.252,-0.083,x) : smooth(-0.371,-0.168,x))
        let bridgeWidth = (doudou ? 0.102-0.026*taper : 0.109-0.073*taper) + 0.006*cos(16*x)
        let bridge = smooth(bridgeWidth+0.021,bridgeWidth-0.021,z) * smooth(-0.299,-0.185,y)
                     * smooth(0.805,0.697,x + 1.77*bridgeReduction)
        let lower = max(cheekPatch,smooth(-0.374,-0.485,y)*smooth(-0.47,-0.24,x))
        let creamMask = lower*(1-bridge)
        let jaw = smooth(-0.319,-0.536,y)
        let gold = smooth(-0.382,-0.153,y)*smooth(0.362,0.068,z)
        var blond = lerp(cream,ivory,limit(0.73+0.29*jaw-0.48*gold))
        blond = lerp(blond,fawn,0.18*gold)
        let whiskerPad = smooth(0.615,0.833,x+bridgeReduction)*smooth(0.153,0.037,z)
        blond = lerp(blond,V3(0.381,0.298,0.251),(doudou ? 0.692 : 0.86)*whiskerPad)
        let grain = 0.5 + 0.5*sin(379*p.z+51*x)*cos(207*x+170*y)
        let pad = smooth(0.561,0.858,x)*smooth(-0.235,-0.423,y)
        let whiskerRoot = smooth(0.206,0.131,z)*smooth(-0.326,-0.413,y)*smooth(0.62,0.75,x)
        blond *= 1 - (0.091+0.175*grain)*pad
        blond = lerp(blond,V3(0.196,0.142,0.128),whiskerRoot*smooth(0.656,0.918,grain)*0.684)
        if doudou {
            let chinEdge = smooth(0.637,0.749,x)*smooth(0.148,0.061,z)
            let shade = smooth(0.047,0.006,abs(y-smile(x,z)+0.004))
            blond = lerp(blond,V3(0.276,0.242,0.224),shade*chinEdge*0.652)
        }
        var color = lerp(blackFur,blond,creamMask)
        color = lerp(color,lerp(fawn,cream*(doudou ? 0.944 : 0.862),smooth(-0.098,0.039,by)),stripe)
        let lipY = y-smile(x,z)
        let lips = smooth(0.347,0.438,x) * smooth(doudou ? 0.034 : 0.029,0.004,abs(lipY))
        color = lerp(color,V3(0.219,0.145,0.127),lips*(doudou ? 0.63 : 1))
        let eyelight = smooth(2.10,1.222,eye)*smooth(0.96,1.177,eye)*smooth(0.114,0.263,x)
        color = lerp(color,V3(0.365,0.316,0.274),eyelight*grain*0.794)
        let eyeDark = smooth(1.317,0.952,eye) * smooth(0.113,0.212,x)
        color = lerp(color,V3(0.064,0.054,0.051),eyeDark)
        // The soft ruff is longer than the mask. Short hairs fan out from the
        // bridge and upward through the two markings rather than across the eye.
        let forehead = smooth(-0.052,0.138,y)
        let hairLength = 0.045 + 0.039*forehead + 0.082*cheek + 0.103*jaw*(1-0.78*muzzle)
        var size = lerp(hairLength,0.028,taper)
        var guide = V3(-0.38, lerp(-0.31,0.93,forehead), sign*(0.62+0.25*cos(20*y)))
        guide = lerp(guide,V3(-0.31,1,sign*0.47),stripe)
        guide = lerp(guide,V3(-0.84,-0.12,0.44*sign),muzzle)
        guide = lerp(guide,V3(-0.92,-0.30,0.213*sign),cheek)
        guide = lerp(guide,V3(-0.52,-0.83,0.34*sign),jaw*(1-0.67*muzzle))
        guide = lerp(guide,V3(-0.92,0.44,0.36*sign),smooth(0.253,0.445,y))
        if doudou {
            // Lower ruff, lay the brow markings flatter and keep the muzzle soft.
            size *= 1 - 0.225*jaw - 0.123*cheek - 0.118*stripe
            guide = lerp(guide,V3(-0.28,0.78,0.212*sign),stripe)
        }
        size *= 1-(doudou ? 0.447 : 0.637)*lips
        size *= 1-0.99*eyeDark
        let nostril = length(V2(z/0.136,(y+0.309)/0.115))
        let behindNose = smooth(1.046,0.76,nostril)*smooth(0.717,0.783,x+bridgeReduction)
        size *= 1-behindNose
        color = lerp(color,V3(0.030,0.021,0.024),behindNose)
        let aroundEye = smooth(0.13,0.25,x)*smooth(2.26,1.08,eye)
        guide = lerp(guide,V3(-0.43,p.y*10,sign*dz*10-0.89*p.z),aroundEye)
        let lift = 0.22 + 0.22*cheek+0.13*forehead + 0.108*jaw
        let radius = 0.00135 - 0.00039*muzzle
        return Coat(color,guide,size,radius,lift,0.153+0.072*cheek)
    }
}

extension Sculpt {
    func skull() {
        surface(165,168,flip:true,density:55_000) { u,v in
            Site(Companion.skull+face.vertex(u,tau*v),Weights(Bone.head),V3(u,v,0))
        } paint: { face.groom($0) }
        // Ridges in front of each fold and the uneven central widow's peak.
        for sign: Float in [-1,1] {
            for _ in 0..<2650 {
                let angle = sign*(0.119+0.593*seed.next())
                let root = face.vertex(0.15+seed.next()*0.212,angle)
                let weight = smooth(0.123,0.369,abs(angle))*smooth(0.72,0.39,abs(angle))
                let extent = (0.04+weight*(sign<0 ? 0.193 : 0.139))*(0.33+0.75*seed.next())
                var direction = V3(-0.27+seed.signed()*0.328,0.81+0.18*cos(75*angle),sign*(0.093+seed.signed()*0.367))
                if doudou {
                    direction.z = direction.z*0.71+sign*(0.213+0.233*cos(17*angle))
                    direction.x -= 0.141
                    direction.y *= sign<0 ? 0.768 : 0.907
                }
                let n = unit(V3(0.132+seed.signed()*0.38,0.843,0.477*sign+seed.signed()*0.39))
                appendHair(Companion.skull+root,n,Weights(Bone.head),black*(0.67+0.5*seed.next()),
                           direction*extent, V3(0.013,0.015,0.008*sign),0.000927,0.427*seed.next())
            }
        }
        if doudou {
            featherCheeks()
            earFlyaways()
        }
    }

    // Layer the flyaways behind the folded ears. A few darker, longer
    // locks interrupt the cream edge of the cheek, with a softer undercoat.
    private func featherCheeks() {
        var fuzz = seed
        for sign: Float in [-1,1] {
            for k in 0..<12 {
                let rank = Float(k)/11
                let origin = 0.162+0.034*rank+fuzz.signed()*0.018
                let angle = 1.247+0.512*rank+0.039*fuzz.signed()
                let sweep = 0.079+0.072*sin(15*rank+0.623*sign)+0.054*fuzz.next()
                let tint = k == 6 || k == 10 ? V3(0.157,0.123,0.109) : black*1.12
                let droop = 0.216+0.092*sin(12*rank)+sign*0.011
                let bone = sign>0 ? Bone.left : Bone.right
                let binding = Weights(Bone.head,bone,0.299*(1-rank))
                for _ in 0..<300 {
                    let root = face.vertex(origin+0.029*fuzz.signed(),sign*(angle+0.078*fuzz.signed()))
                    let length = (0.421+0.676*fuzz.next())*(1.066-0.27*rank)
                    let n = unit(V3(-0.234,0.469-rank,sign))
                    let dir = V3(-0.168+0.029*fuzz.signed(),-droop+0.033*fuzz.signed(),sign*(sweep+0.024*fuzz.signed()))
                    let bend = V3(-0.019+0.008*fuzz.signed(),0.019+0.043*cos(17*rank),sign*(0.011+0.036*sin(16*rank)+0.007*fuzz.signed()))
                    appendHair(Companion.skull+root,n,binding,tint*(0.672+0.548*fuzz.next()),
                               dir*length,bend*length,0.00062+fuzz.next()*0.00052,0.58*fuzz.next())
                }
            }
        }
    }

    private func earFlyaways() {
        var tufts = seed
        for sign: Float in [-1,1] {
            let ear = sign>0 ? Bone.left : Bone.right
            for i in 0..<6 {
                let fan = Float(i)/5
                let u = 0.239+0.358*fan
                let shaft = V3(-0.162-0.113*fan,-0.264+0.042*fan,sign*(0.137+0.063*sin(9.6*fan+sign)))
                for _ in 0..<137 {
                    let a = u + tufts.signed()*0.059
                    let cut = spline(Self.hangingFold,a)
                    let root = V3(-0.107-0.044*tufts.next(),cut.z+0.081+0.109*tufts.next(),sign*(cut.x-0.015))
                    let n = unit(V3(-0.73,-0.17,sign))
                    let sway = V3(0.039*tufts.signed(),0.023*tufts.signed(),0.021*tufts.signed())
                    let pigment = i == 3 ? V3(0.238,0.179,0.134) : black*1.12
                    let length = 0.326+0.693*tufts.next()
                    let arc = V3(-0.031,0.017*sin(fan*13)-0.024,sign*(0.013*cos(11*fan)+0.011))
                    appendHair(Companion.skull+root,n,Weights(Bone.head,ear,smooth(0.089,0.684,a)),
                               pigment*(0.731+0.468*tufts.next()),(shaft+sway)*length,
                               (arc+sway*0.216)*length,0.00083,0.47*tufts.next())
                }
            }
        }
    }

    func eyes() {
        for sign: Float in [-1,1] {
            func cornea(_ u: Float, _ v: Float, _ rim: Bool) -> Site {
                let angle = tau*v
                let distance = rim ? 1 + 0.21*u : max(0.001,u)
                let dx = cos(angle)*distance, dy = sin(angle)*distance
                let z = dx*((doudou ? 0.092 : 0.089)+0.002*sign*dx)
                let y = dy*((doudou ? 0.073 : 0.072)-(doudou ? 0.025 : 0.012)*dx*dx) + (doudou ? -0.0024 : 0.006)*dx - 0.009*dx*dx*smooth(0.32,1,-dx)
                    - 0.004*smooth(-0.21,0.63,dy)*smooth(0.29,1,dx)
                let o = face.orbit(sign)
                var q = o.center + o.across*z + o.up*y
                let sag = sqrt(max(0.0001,0.097*0.097-0.079*0.079*distance*distance))-0.05629
                q += o.outward*(rim ? 0.007+0.009*sin(.pi*u)-0.027*u*u : 0.007+(doudou ? 0.641 : 0.878)*sag)
                return Site(Companion.skull+q,Weights(Bone.head),V3(dx,dy,sign))
            }
            surface(23,80,.eye,flip:sign>0) { u,v in cornea(u,v,false) } paint: { _ in Coat(.zero) }
            // A second, slightly larger curved surface slides over the
            // intact globe. Its two margins meet just below the iris centre.
            let orbit = face.orbit(sign)
            func fold(_ u: Float, _ v: Float) -> Site {
                var patch = cornea(u,v,false)
                patch.p += orbit.outward*(0.0038+0.0029*(1-u*u))
                return patch
            }
            surface(23,80,.eyelid,flip:sign>0,site:fold) { _ in Coat(V3(0.105,0.098,0.094)) }
            // Short hairs over the eyelid are only revealed once the moving
            // margin passes each follicle. Their phase is encoded as -(1+k).
            var dust = seed
            for _ in 0..<2940 {
                let u = sqrt(dust.next()), v = dust.next()
                let patch = fold(u,v)
                let x = patch.uv.x, y = patch.uv.y
                let edge = sqrt(max(0.001,1-x*x))
                let meeting = (-0.159+0.057*x)*edge*edge
                let upper = y>=meeting
                let phase = upper ? (edge-y)/(edge-meeting) : (edge+y)/(edge+meeting)
                let away: Float = upper ? 1 : -1
                let n = unit(orbit.outward + (orbit.across*x+orbit.up*y)*(0.81+0.49*u*u))
                let spread = orbit.across*(0.661+0.426*x+0.31*dust.signed())
                let vertical = orbit.up*(0.601*away+0.302*dust.signed())
                let tangent = spread+vertical
                let guide = unit(tangent-n*dot(tangent,n)+n*(0.266+0.12*dust.next()))
                let length = (0.006+0.014*abs(y-meeting)+u*0.003)*(0.64+0.781*dust.next())
                let color = V3(0.163,0.144,0.132)*(0.493+0.695*dust.next())
                appendHair(patch.p+n*0.00056,n,patch.binding,color,guide*length,
                           n*(length*0.157),0.00034+0.00042*dust.next(),-1-limit(phase))
            }
            surface(7,80,.lid,flip:sign>0) { u,v in cornea(u,v,true) } paint: { p in
                let d = length(V2(p.uv.x,p.uv.y))
                return Coat(lerp(V3(0.085,0.062,0.059),black, smooth(1.07,1.27,d)))
            }
        }
    }

    static let hangingFold: [F4] = [
        F4(0.224,0.419,0.388,0.026),F4(0.289,0.462,0.219,0.073),
        F4(0.365,0.451,0.130,0.092),F4(0.417,0.434,0.057,0.104),
        F4(0.471,0.410,0.060,0.105),F4(0.523,0.393,0.023,0.091),
        F4(0.577,0.377,0.081,0.079),F4(0.627,0.350,0.154,0.049),
        F4(0.679,0.329,0.268,0.022),F4(0.696,0.314,0.308,0.003)
    ]

    func foldedEars() {
        // Each folded leaf wraps from the rounded base through a broad,
        // slightly raised outer corner and back to the feathered lower fringe.
        let arch: [F4] = doudou ? Self.hangingFold : [
            F4(0.215,0.422,0.374,0.017), F4(0.284,0.476,0.207,0.077),
            F4(0.353,0.452,0.104,0.105), F4(0.435,0.421,-0.002,0.135),
            F4(0.506,0.411,-0.034,0.123), F4(0.562,0.389,0.033,0.101),
            F4(0.619,0.356,0.129,0.073), F4(0.676,0.331,0.169,0.052),
            F4(0.713,0.297,0.232,0.031), F4(0.726,0.278,0.265,0.005)
        ]
        for sign: Float in [-1,1] {
            let bone = sign>0 ? Bone.left : Bone.right
            surface(56,64,flip:sign<0,density:51_000) { u,v in
                let cut = spline(arch,u)
                let f = 0.5+0.5*cos(tau*v)
                let y = lerp(cut.z,cut.y,f) + sign*(-0.018 + 0.020*u)
                let z = cut.x - 0.025*(1-f)*sin(Float.pi*u)
                var x = -0.137 + 0.116*(1-f) + 0.026*sin(u*Float.pi) + cut.w*sin(tau*v)
                      - 0.154*smooth(0.63,0.989,u)
                if doudou {
                    let ridge = exp(-pow((f-0.835)/0.129,2))
                    x += 0.079 + 0.046*ridge - 0.043*(1-f) + 0.061*smooth(0.53,1,u)
                }
                let weight = smooth(0.102,0.566,u)
                return Site(Companion.skull+V3(x,y,z*sign),Weights(Bone.head,bone,weight),V3(u,f,v))
            } paint: { p in
                let u = p.uv.x, f = p.uv.y
                let edge = smooth(0.41,0,f)
                let fold = smooth(0.41,0.95,f)
                let back = smooth(0.49,0.61,p.uv.z)
                let brown = smooth(0.065,0.26,f)*smooth(0.65,0.34,f)*smooth(0.32,0.61,u)*back
                let color = lerp(black*(0.86-0.29*edge),V3(0.369,0.273,0.207),0.64*brown)
                let guide = V3(-0.327-0.06*f,-1.0 + 0.921*fold,sign*(0.11+0.81*fold))
                if doudou {
                    let halo = smooth(0.402,0.61,u)*smooth(0.985,0.693,u)
                    let salt = cos(13.2*u+5*f) * sin(21.4*u-2*f)
                    var fringe = guide
                    fringe.z += sign*(0.193*halo+0.113*salt)
                    let tufts = smooth(0.571,0.814,u)*smooth(0.649,0.266,f)
                    let tint = lerp(color,V3(0.319,0.219,0.16),tufts*0.247)*(1.16+0.436*halo+0.155*salt)
                    return Coat(tint,fringe,0.062+0.046*edge+0.017*fold,0.00129,0.160,0.177)
                }
                return Coat(color,guide,0.098+0.065*edge+0.023*fold,0.00143,0.214,0.192)
            }
        }
    }
}
