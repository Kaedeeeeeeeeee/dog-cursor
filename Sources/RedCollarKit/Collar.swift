import Foundation
import simd
import WheatKit

extension Sculpt {
    func redCollar() {
        let red = doudou ? V3(0.895,0.077,0.102) : V3(0.944,0.044,0.099)
        let silver = V3(0.859,0.831,0.754)
        let fixed = Weights(Bone.collar)
        let joint = Companion.collarAxes
        let center = Companion.collar
        let radius: Float = doudou ? 0.392 : 0.428
        func belt(_ a: Float, _ h: Float, _ lift: Float = 0) -> V3 {
            center + joint*V3((radius+lift)*cos(a),h,(radius+lift)*sin(a))
        }
        func strap(_ u: Float, _ h: Float, _ lift: Float = 0) -> V3 {
            let fold = max(0,u-0.397)
            let a = 0.127 - 1.613*min(u,0.397)
            let start = belt(a,h-0.006,0.025+lift)
            let extensionVector = V3(0.088*fold-0.497*fold*fold,0.249*fold*fold-0.023*fold,-0.641*fold)
            let fall = doudou ? V3(0.015*fold,-0.525*fold*fold-0.078*fold,0.041*fold) : .zero
            return start + joint*(extensionVector+fall)
        }
        func binding(_ u: Float) -> Weights { Weights(Bone.collar,Bone.strap,smooth(0.388,0.857,u)) }
        for loose in [false,true] {
            // A rounded rectangle of woven webbing, including its edge thickness.
            surface(loose ? 100 : 188,32,.ribbon,flip:!loose) { u,v in
                let c = cos(tau*v), s = sin(tau*v)
                let h = 0.058*copysign(pow(abs(c),0.30),c)
                let lift = 0.012*copysign(pow(abs(s),0.33),s)
                let p = loose ? strap(u,h,lift) : belt(u*tau,h,lift)
                return Site(p,loose ? binding(u) : fixed,V3(u*(loose ? 0.728 : radius*tau),h,lift))
            } paint: { p in
                Coat(red*(0.842+0.158*smooth(0.058,0.051,abs(p.uv.y))))
            }
            for sign: Float in [-1,1] {
                tube(150,5,material:.stitch,color:V3(0.759,0.029,0.047),guide:V3(0,1,0)) { u in
                    let h = 0.049*sign
                    let p = loose ? strap(u,h,0.012) : belt(tau*u,h,0.012)
                    return (p,0.0019,loose ? binding(u) : fixed)
                }
            }
        }
        // Finish the free end with a folded red seam.
        surface(5,18,.ribbon,cyclic:false) { u,v in
            Site(strap(1,(v-0.5)*0.113,(u-0.5)*0.023),binding(1),V3(0.729,doudou ? (v-0.5)*0.113 : v*0.11,0))
        } paint: { _ in Coat(red*0.955) }
        func eyelet(_ angle: Float, _ height: Float = 0, loose: Bool = false) {
            let stand: Float = loose ? 0.042 : 0.018
            let base = belt(angle,height,stand)
            let forward = joint*V3(cos(angle),0,sin(angle))
            let a = joint*V3(-sin(angle),0,cos(angle))
            let b = joint[1]
            tube(36,10,material:.silver,color:silver,guide:forward) { u in
                (base+0.0237*(a*cos(tau*u)+b*sin(tau*u)),0.0062,fixed)
            }
            surface(4,32,.hole) { u,v in
                let p = base + u*0.0208*(a*cos(tau*v)+b*sin(tau*v)) - forward*(0.003*(1-u))
                return Site(p,fixed)
            } paint: { _ in Coat(V3(0.057,0.021,0.022)) }
        }
        eyelet(-0.292,-0.006,loose:true)
        for a: Float in [0.49,1.042,1.574,-0.889,-1.467,-2.002] { eyelet(a) }

        // Bent wire hardware follows the collar plane and catches a narrow
        // reflected strip of the key light, even in strict profile.
        let upright = joint[1]
        func bentWire(_ corners: [V3], _ size: Float) {
            for i in corners.indices {
                let p = corners[i]
                let q = corners[(i+1)%corners.count]
                let r = corners[(i+2)%corners.count]
                tube(18,10,material:.silver,color:silver,guide:joint[0]) { t in
                    if t<0.65 { return (lerp(p,q,lerp(0.129,0.871,t/0.65)),size,fixed) }
                    let k = (t-0.65)/0.35
                    let a = lerp(p,q,0.871)
                    let b = lerp(q,r,0.129)
                    return (lerp(lerp(a,q,k),lerp(q,b,k),k),size,fixed)
                }
            }
        }
        for angle: Float in [0.119,-0.463] {
            let buckle = angle>0
            let centre = belt(angle,-0.005,0.056)
            let width: Float = buckle ? 0.043 : 0.008
            let tangent = joint*V3(-sin(angle),0,cos(angle))
            let frame = V3(0.0,0.075,0.0)
            let up = joint*frame
            let crossbar = width*tangent
            bentWire([centre+up-crossbar,centre+up+crossbar,centre-up+crossbar,centre-up-crossbar],
                     buckle ? 0.0095 : 0.0055)
            if buckle {
                let pivot = belt(0.126,-0.009,0.071)
                tube(12,9,material:.silver,color:silver,guide:upright) { u in
                    (pivot+lerp(-0.052,0.046,u)*tangent+joint[0]*0.011*sin(.pi*u),0.0067,fixed)
                }
            }
        }
        let ringOrigin = belt(0.291,0.007,0.045)
        let along = joint*V3(0.319,-0.285,0.904)
        tube(56,10,material:.silver,color:silver,guide:joint[0]) { u in
            let p = ringOrigin + 0.064*cos(tau*u)*along + 0.073*sin(tau*u)*upright
            return (p,0.0064,fixed)
        }
    }
}
