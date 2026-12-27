import Foundation
import simd
import WheatKit

extension Sculpt {
    func nose() {
        // The nostrils are scooped into the two alae. The lower lobes meet
        // at a groove continuing into the dark vertical philtrum.
        let profiles: [F4] = [
            F4(-0.411,0.811,0.018,0.007),F4(-0.406,0.816,0.034,0.049),
            F4(-0.388,0.820,0.052,0.069),F4(-0.357,0.823,0.064,0.093),
            F4(-0.327,0.824,0.077,0.114),F4(-0.296,0.821,0.077,0.123),
            F4(-0.264,0.811,0.071,0.116),F4(-0.243,0.806,0.052,0.089),
            F4(-0.228,0.802,0.029,0.050),F4(-0.224,0.800,0.002,0.005)
        ]
        surface(61,132,.nose) { u,v in
            let r = spline(profiles,u)
            let z = r.w*sin(v*tau)
            let a = abs(z)
            let y = r.x + 0.012*smooth(0,0.106,a)
            let front = smooth(-0.06,0.47,cos(v*tau))
            let trough = 0.012*exp(-pow(a/0.009,2))*smooth(-0.297,-0.367,y)
            let hollow = length(V2((a-0.060)/0.030,(y+0.338-0.36*(a-0.061))/0.029))
            let wing = length(V2((a-0.089)/0.023,(y+0.336-0.51*(a-0.089))/0.009))
            let rim = exp(-pow((hollow-1.32)/0.35,2))
            let relief = 0.026*exp(-1.04*hollow*hollow) + 0.008*exp(-wing*wing) - 0.0037*rim
            let x = r.y + 0.015 + r.z*cos(v*tau) - front*(relief+trough)
            let nostril = max(smooth(1.19,0.682,hollow),smooth(1.38,0.46,wing))
            let groove = max(nostril,smooth(0.002,0.011,trough))
            return Site(Companion.skull+V3(x-face.bridgeReduction,y+0.25*face.bridgeReduction,z*(doudou ? 0.952 : 1)),Weights(Bone.head),V3(z,y,front*groove))
        } paint: { p in
            Coat(lerp(V3(0.122,0.109,0.105),V3(0.012,0.008,0.011),p.uv.z))
        }
    }

    func lips() {
        let head = Weights(Bone.head)
        var end: Float = 0.95
        for _ in 0..<7 {
            let p = face.vertex(end,.pi)
            end -= (p.y - face.smile(p.x,0))*0.38
        }
        for sign: Float in [-1,1] {
            tube(84,10,material:.lip,color:V3(0.165,0.109,0.098),guide:V3(0,1,0)) { t in
                let u = lerp(0.531,end,t*(2-t))
                var lo: Float = .pi/2, hi: Float = .pi
                for _ in 0..<15 {
                    let mid = (lo+hi)/2
                    let p = face.vertex(u,mid)
                    if p.y>face.smile(p.x,p.z) { lo=mid } else { hi=mid }
                }
                var q = face.vertex(u,hi*sign)
                q.z += sign*(doudou ? 0.0068 : 0.010)*smooth(0.995,0.86,t)
                q.x += (doudou ? 0.0012 : 0.007)*smooth(0.36,0.91,t)
                let edge = doudou ? 0.812-0.371*smooth(0.689,0.38,t)-0.36*exp(-pow((t-0.435)/0.09,2)) : 1
                let r = (0.006+0.006*smooth(0.49,0.867,t))*smooth(0,0.051,t)*edge
                return (q+Companion.skull,r,head)
            }
            for i in 0..<12 {
                let u = 0.722+0.091*seed.next()
                let a = (1.441+0.715*seed.next())*sign
                let origin = face.vertex(u,a)
                let extent = (0.159+0.329*seed.next())*(doudou ? 0.875 : 1)
                let d = unit(V3(-0.798+seed.signed()*0.275,seed.signed()*0.542 - 0.279,sign))
                let bow = V3(0.017,0.023+seed.next()*0.029,sign*0.025)
                let tone = seed.next()<0.17 ? V3(0.728,0.612,0.549) : V3(0.192,0.135,0.108)
                tube(16,5,material:.lip,color:tone,guide:V3(0,1,0)) { w in
                    let p = origin + d*(w*extent) + bow*(w*(1-w)*4)
                    return (Companion.skull+p, (0.00091-0.00087*w)*(doudou ? 0.78 : 1)*(i>9 ? 0.69 : 1),head)
                }
            }
        }
        tube(12,9,material:.lip,color:V3(0.114,0.078,0.066),guide:V3(0,0,1)) { u in
            let p = V3(0.839-face.bridgeReduction+0.008*cos(.pi*u),-0.395-0.101*u+face.bridgeReduction*0.24,0)
            return (Companion.skull+p,0.0045-0.0037*u,head)
        }
    }
}
