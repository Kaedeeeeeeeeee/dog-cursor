import Foundation
import simd
import WheatKit

extension Sculpt {
    func mainCoat() {
        // Tuck behind the ribs, rounded pelvis, deep brisket, smooth withers.
        let profile: [F4] = [
            F4(-1.32,1.51,1.44,0.025), F4(-1.255,1.645,1.227,0.218),
            F4(-1.102,1.762,1.062,0.333), F4(-0.883,1.827,1.004,0.401),
            F4(-0.654,1.812,0.992,0.371), F4(-0.481,1.789,1.012,0.355),
            F4(-0.246,1.776,0.981,0.369), F4(0.021,1.785,0.892,0.427),
            F4(0.322,1.812,0.833,0.469), F4(0.563,1.876,0.806,0.470),
            F4(0.723,1.887,0.833,0.438), F4(0.913,1.803,0.918,0.406),
            F4(1.056,1.691,1.034,0.351), F4(1.158,1.582,1.141,0.264),
            F4(1.208,1.476,1.256,0.142), F4(1.225,1.395,1.349,0.025)
        ]
        surface(99,104,flip:true,density:20_000) { u,v in
            let r = spline(profile,u)
            let y = lerp(r.z,r.y,0.5+0.5*cos(tau*v))
            let z = r.w*sin(tau*v) * (1 - 0.106*smooth(1.34,0.84,y))
            return Site(V3(r.x,y,z),Weights(Bone.trunk))
        } paint: { q in
            let p = q.p
            let sign = limit(p.z/0.155,-1,1)
            let width = abs(p.z)
            let height = p.y - 1.37
            let bibTop = 1.184 + 0.175*smooth(0.099,0.315,width) - 0.119*smooth(1.169,0.91,p.x)
            let bibFloor = doudou ? 1.091 - 0.304*smooth(0.095,0.306,width) : 1.033 - 0.214*smooth(0.169,0.344,width)
            let bib = smooth(0.65,1.023,p.x)*smooth(bibTop+0.027,bibTop-0.027,p.y) *
                      smooth(bibFloor-0.03,bibFloor+0.019,p.y)
            let belly = smooth(-0.235,-0.536,height)
            let chest = smooth(0.53,1.037,p.x)
            let base = black*(1.04+0.07*cos(6*p.x+8*p.y) - 0.34*belly)
            let direction = V3(-0.98+0.88*chest, -0.25 - 0.72*chest - 0.24*belly,0.23*sign)
            let size = 0.076+0.046*belly+0.049*chest
            return Coat(lerp(base,ivory,bib),direction,size,0.00166,0.266+0.175*chest,0.159)
        }

        let neck: [F4] = [
            F4(-0.731,0.157,0.200,-0.018), F4(-0.574,0.393,0.384,0.025),
            F4(-0.420,0.509,0.427,0.034), F4(-0.258,0.480,0.425,0.024),
            F4(-0.118,0.402,0.390,0.004), F4(-0.060,0.384,0.382,0.0),
            F4(0.053,0.383,0.379,0.0), F4(0.128,0.419,0.385,-0.021),
            F4(0.287,0.428,0.380,-0.056), F4(0.455,0.392,0.362,-0.079),
            F4(0.588,0.318,0.315,-0.086), F4(0.758,0.1,0.129,-0.104)
        ]
        surface(70,88,density:23_000) { u,v in
            let r = spline(neck,u)
            let taper = doudou ? 0.908 - 0.077*smooth(-0.074,0.237,r.x) + 0.089*smooth(-0.115,-0.581,r.x) : 1
            let p = Companion.collar + Companion.collarAxes * V3(taper*r.y*cos(tau*v)+r.w,r.x,taper*r.z*sin(tau*v))
            let skin = r.x<0 ? Weights(Bone.collar,Bone.trunk,smooth(-0.066,-0.539,r.x))
                             : Weights(Bone.collar,Bone.head,smooth(0.078,0.707,r.x))
            return Site(p,skin,V3(r.x,cos(tau*v),sin(tau*v)))
        } paint: { q in
            let band = smooth(0.074,0.178,abs(q.uv.x))
            let behind = smooth(-0.319,-0.922,q.uv.y)
            let bib = smooth(-0.231,-0.334,q.uv.x)*smooth(0.23,0.864,q.uv.y) *
                      smooth(1.305,1.148,q.p.y-0.28*abs(q.p.z))
            let base = black*(0.70+0.29*band)
            let flow = V3(-0.212-0.68*behind,-0.94+0.47*behind,0.31*q.uv.z)
            return Coat(lerp(base,ivory,bib),flow,(0.124+0.065*behind)*band*(doudou ? 0.824 : 1),0.0016,0.356,0.236)
        }
    }

    func legs() {
        for i in 0..<4 {
            let front = i<2
            let sign: Float = i%2 == 0 ? 1 : -1
            let start = Bone.limb(i)
            let j = Companion.bindChains[i]
            // Centreline fraction (one per joint), fore/aft radius and width.
            let columns: [F4] = front ? [
                F4(-0.58,0.054,0.079,0.048), F4(-0.36,0.201,0.242,0.134),
                F4(-0.08,0.245,0.275,0.189), F4(0.18,0.241,0.253,0.187),
                F4(0.48,0.189,0.195,0.181), F4(0.78,0.163,0.162,0.136),
                F4(0.958,0.156,0.132,0.116), F4(1.143,0.144,0.112,0.108),
                F4(1.5,0.118,0.093,0.096), F4(1.947,0.095,0.094,0.080),
                F4(2.25,0.094,0.098,0.086), F4(2.639,0.085,0.086,0.080),
                F4(3,0.079,0.088,0.082), F4(3.46,0.034,0.048,0.045)
            ] : [
                F4(-0.59,0.033,0.067,0.045), F4(-0.36,0.211,0.276,0.154),
                F4(-0.01,0.272,0.348,0.201), F4(0.24,0.249,0.355,0.201),
                F4(0.51,0.239,0.311,0.170), F4(0.835,0.164,0.295,0.139),
                F4(1.0,0.138,0.236,0.123), F4(1.18,0.166,0.212,0.119),
                F4(1.55,0.151,0.152,0.106), F4(1.794,0.122,0.118,0.096),
                F4(2.01,0.094,0.083,0.081), F4(2.32,0.078,0.077,0.07),
                F4(2.73,0.067,0.075,0.069), F4(3.00,0.071,0.072,0.072),
                F4(3.46,0.031,0.043,0.039)
            ]
            surface(articulated ? 91 : 65,48,flip:true,density:24_000) { u,v in
                let r = spline(columns,u)
                let id = Int(limit(floor(r.x),0,3))
                var p = lerp(j[id],j[id+1],r.x-Float(id))
                if r.x < 0 { p = j[0]+V3(0,-r.x*0.537,0) }
                let c = cos(tau*v), s = sin(tau*v)
                var breadth = c>0 ? r.y : r.z
                var width = r.w
                if articulated {
                    // A caudal olecranon, forward stifle and a small heel point.
                    // Taper the shaft below each joint without shortening the sock.
                    let shaft = smooth(0.97,1.31,r.x)*smooth(1.93,1.64,r.x)
                    let cuff = exp(-pow((r.x-2.012)/0.174,2))
                    let bump = exp(-pow((r.x-0.969)/0.179,2))
                    breadth *= 1-(front ? 0.117:0.084)*shaft
                    width *= 1-0.043*shaft
                    if (c<0) == front { breadth += bump*(front ? 0.037:0.034) }
                    if (c>0) == front { breadth += cuff*(front ? 0.014:0.026) }
                    width += 0.007*cuff+0.009*bump
                }
                p.x += c*breadth
                p.z += s*width
                let weights: Weights
                if r.x < 0.48 {
                    weights = Weights(Bone.trunk,start,smooth(-0.26,0.43,r.x))
                } else {
                    let b = Int(limit(floor(r.x-0.5),0,2))
                    // Constrain blending to the actual joint instead of averaging
                    // most of both straight shafts. The fur uses these same weights.
                    let joint = Float(b)+1
                    let span: Float = b==0 ? 0.219 : b==1 ? 0.196 : 0.309
                    let mix = articulated ? smooth(joint-span,joint+span,r.x)
                                          : smooth(Float(b)+0.58,Float(b)+1.39,r.x)
                    weights = Weights(start+b,start+b+1,mix)
                }
                return Site(p,weights,V3(r.x,c,s*sign))
            } paint: { q in
                let t = q.uv.x
                let outside = smooth(0.14,0.93,q.uv.z)
                let frontEdge = smooth(-0.33,0.92,q.uv.y)
                let high = smooth(1.63,0.36,t)
                let mask: Float
                if front {
                    let sock = 0.386+1.061*outside + 0.262*(1-frontEdge)
                    let inner = smooth(0.684,0.139,q.uv.z)
                    let bib = smooth(0.126,0.379,t)*smooth(0.081,0.631,frontEdge)*inner
                    let shoulder = smooth(-0.938,-0.508,q.uv.y)*smooth(-0.175,0.033,t)*smooth(0.899,0.472,t)
                    let blaze = max(shoulder,smooth(-0.42,0.174,q.uv.y)*smooth(-0.014,0.174,t)*smooth(0.866,0.539,t))
                    let sleeve = smooth(-0.114,0.422,q.uv.z)*smooth(0.342,0.737,t)*smooth(1.65,1.091,t)
                    mask = max(blaze,max(bib,smooth(sock-0.075,sock+0.107,t)))*(1-sleeve)
                } else {
                    let edge = 1.167+0.619*outside - 0.94*frontEdge
                    mask = max(smooth(edge-0.125,edge+0.091,t),smooth(-0.15,-0.84,q.uv.z)*smooth(0.61,1.1,t))
                }
                let sock = lerp(ivory,fawn,(front ? 0.19 : 0.49)*high + 0.056*outside)
                let pigment = lerp(black,sock,mask)*(0.83+0.17*smooth(-1,0.08,q.uv.z))
                let length: Float = 0.034+high*(front ? 0.041 : 0.062)
                return Coat(pigment,V3(-0.246,-1,0.377*sign),length,0.00134,0.243,0.166)
            }

            let base = j[4]
            let ball: Float = front ? 1.04 : 0.962
            surface(41,48,flip:true,density:33_000) { u,v in
                let a = .pi*(u-0.5)
                let x = 0.024 + 0.194*sin(a)
                let z = 0.117*cos(a)*sin(tau*v)*(1+0.139*sin(a))
                let cleft = exp(-pow((abs(z)-0.041)/0.009,2))*smooth(0.045,0.179,x)
                let y = 0.092 - 0.036*sin(a) + cos(tau*v)*0.108*cos(a) - 0.019*cleft
                let pos = V3(x-0.006*cleft,max(0.003,y),z)*ball
                return Site(base+pos,Weights(start+3),V3(cleft,x,z))
            } paint: { q in
                let tint = ivory*(0.97-q.uv.x*0.194)
                return Coat(tint,V3(0.57,-0.78,3*q.uv.z),0.026,0.0011,0.268,0.23)
            }
            for z: Float in [-0.068,0.012,0.074] {
                tube(7,8,material:.nail,color:V3(0.324,0.234,0.173),guide:V3(0,0,1)) { t in
                    let x = 0.179 + 0.045*t - 6.9*z*z
                    let y = 0.065-0.028*t*t
                    return (base+V3(x,y,z)*ball,0.014*(1-0.92*t),Weights(start+3))
                }
            }
        }
    }

    func plume() {
        surface(87,58,density:34_000) { u,v in
            let index = u*Float(Bone.tailLinks)
            let i = min(Int(index),Bone.tailLinks-1)
            let weights = Weights(Bone.tail+i,Bone.tail+i+1,index-Float(i))
            let core = 0.081 + 0.044*sin(.pi*u)-0.077*smooth(0.62,1,u)
            let radial = V3(0,cos(tau*v),sin(tau*v))
            let p = Companion.tailBase + V3(-u*Companion.tailLength,0,0) + core*radial
            return Site(p,weights,V3(u,radial.y,radial.z))
        } paint: { p in
            let u = p.uv.x
            let skirt = smooth(0.381,-0.92,p.uv.y)
            let body = sin(.pi*pow(u,1.24))
            let tint = lerp(black,V3(0.172,0.145,0.128),0.53*skirt*smooth(0.18,0.97,u))
            let guide = V3(-1,-0.316+0.12*cos(tau*u),0.154*p.uv.z)
            return Coat(tint,guide,0.166 + body*(0.246+0.227*skirt),0.00167,0.19+0.196*body,0.159)
        }
    }
}
