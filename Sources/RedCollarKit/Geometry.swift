import Foundation
import simd
import WheatKit

/// Deterministic grooming, entirely local. A hair stays attached to its
/// triangle and the same bone pair as the skin throughout the animation.
struct Seed {
    private var state: UInt64 = 0x51e3ad01
    @inline(__always) mutating func next() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float(state >> 40) * (1/16_777_216)
    }
    @inline(__always) mutating func signed() -> Float { 2*next()-1 }
}
func spline<T: SIMD>(_ knots: [T], _ t: Float) -> T where T.Scalar == Float {
    let scaled = limit(t)*Float(knots.count-1)
    let i = min(knots.count-2, Int(scaled))
    let v = scaled-Float(i)
    let a = knots[max(i-1,0)], b = knots[i], c = knots[i+1], d = knots[min(i+2,knots.count-1)]
    let m = 0.5*(c-a)
    let n = 0.5*(d-b)
    let f = 3*(c-b) - 2*m - n
    let g = 2*(b-c) + m + n
    return b + v*(m + v*(f + v*g))
}

/// Keep the four float4s aligned with Site in Portrait.metal.
struct Vertex {
    var p: F4
    var n: F4
    var color: F4
    var uv: F4
}
struct Filament {
    var p: F4
    var n: F4
    var color: F4
    var end: F4
    var bend: F4
}
struct Site {
    var p: V3
    var binding: Weights
    var uv: V3
    var n = V3.zero
    init(_ p: V3, _ binding: Weights, _ uv: V3 = .zero) {
        self.p = p
        self.binding = binding
        self.uv = uv
    }
}
struct Coat {
    var color: V3
    var direction: V3
    var length: Float
    var radius: Float
    var raise: Float
    var scatter: Float
    init(_ color: V3, _ direction: V3 = .zero, _ length: Float = 0, _ radius: Float = 0.0013,
         _ raise: Float = 0.34, _ scatter: Float = 0.20) {
        self.color = color
        self.direction = direction
        self.length = length
        self.radius = radius
        self.raise = raise
        self.scatter = scatter
    }
}
enum Material: Int {
    case coat, eye, lid, nose, lip, ribbon, silver, hole, stitch, nail, eyelid
}
let black = V3(0.058,0.058,0.061)
let ivory = V3(1.078,1.019,0.897)
let cream = V3(1.06,0.941,0.773)
let fawn  = V3(0.882,0.718,0.533)
let charcoal = V3(0.116,0.087,0.081)

/// Selection is explicit in the renderer and in each local app bundle.
/// Both editions share the same world, lights, motor and camera units.
public enum PortraitModel: String {
    case redCollar, doudou, tennis
    public var isDoudou: Bool { self != .redCollar }

    public var displayName: String { isDoudou ? "豆豆" : "红项圈" }
    var cranium: V3 { isDoudou ? V3(0.862,0.864,0.838) : V3(repeating:1) }
    var offset: V3 { isDoudou ? V3(-0.021,-0.061,0) : .zero }
}

final class Sculpt {
    let face: Face
    let articulated: Bool
    var doudou: Bool { face.doudou }
    var vertices = [Vertex]()
    var triangles = [UInt32]()
    var strands = [Filament]()
    private let strandStep: Int
    private var generatedStrands = 0
    var seed = Seed()

    init(model: PortraitModel = .redCollar, strandStep: Int = 1) {
        self.strandStep = strandStep
        articulated = model == .tennis
        face = Face(doudou:model.isDoudou)
        vertices.reserveCapacity(145_000)
        triangles.reserveCapacity(780_000)
        strands.reserveCapacity(725_000 / strandStep)
        skull()
        eyes()
        nose()
        lips()
        foldedEars()
        mainCoat()
        legs()
        plume()
        redCollar()
        // The original draw uses floor(count / step) instances.
        if !generatedStrands.isMultiple(of: strandStep) { strands.removeLast() }
    }

    /// A two-dimensional parameterization shared by skin, fur, and accessories.
    /// Density is per *surface area*, avoiding poles and rings of stray hairs.
    func surface(_ uCount: Int, _ vCount: Int, _ material: Material = .coat,
                 cyclic: Bool = true, flip: Bool = false, density: Float = 0,
                 site: (Float, Float) -> Site, paint: (Site) -> Coat) {
        let origin = vertices.count
        let width = vCount+1
        var points = [Site]()
        points.reserveCapacity((uCount+1)*width)
        for u in 0...uCount {
            for v in 0...vCount {
                points.append(site(Float(u)/Float(uCount),Float(v)/Float(vCount)))
            }
        }
        for u in 0...uCount {
            for v in 0...vCount {
                let i = u*width+v
                let a = max(0,u-1)*width+v, b = min(uCount,u+1)*width+v
                let c = u*width + (v==0 ? (cyclic ? vCount-1 : 0) : v-1)
                let d = u*width + (v==vCount ? (cyclic ? 1 : vCount) : v+1)
                let n = cross(points[b].p-points[a].p,points[d].p-points[c].p)
                var point = points[i]
                point.n = unit(flip ? -n : n)
                points[i].n = point.n
                let value = paint(point)
                let shade = value.color * (material == .coat && value.length>0.001 ? 0.856 : 1)
                let w = point.binding
                vertices.append(Vertex(p:F4(point.p,Float(w.a)),n:F4(point.n,Float(w.b)),
                                       color:F4(shade,w.t),uv:F4(point.uv,Float(material.rawValue))))
            }
        }
        for u in 0..<uCount {
            for v in 0..<vCount {
                let i = u*width+v
                let a = UInt32(origin+i), b = a + UInt32(width)
                triangles += [a,b,a+1, a+1,b,b+1]
                if density > 0 {
                    grow(points[i],points[i+width],points[i+1],density,paint)
                    grow(points[i+1],points[i+width],points[i+width+1],density,paint)
                }
            }
        }
    }

    private func grow(_ a: Site, _ b: Site, _ c: Site, _ density: Float, _ paint: (Site) -> Coat) {
        let area = 0.5*length(cross(b.p-a.p,c.p-a.p))
        let count = Int(area*density + seed.next())
        if count == 0 { return }
        for _ in 0..<count {
            let f = sqrt(seed.next())
            let x = 1-f, y = f*seed.next(), z = f-y
            var weight = a.binding
            if weight.a == b.binding.a && weight.a == c.binding.a &&
                weight.b == b.binding.b && weight.b == c.binding.b {
                weight.t = x*weight.t + y*b.binding.t + z*c.binding.t
            } else if y>x && y>z { weight = b.binding }
            else if z>x { weight = c.binding }
            var root = Site(x*a.p+y*b.p+z*c.p,weight,x*a.uv+y*b.uv+z*c.uv)
            root.n = unit(x*a.n+y*b.n+z*c.n)
            let fur = paint(root)
            guard fur.length > 0.0005 else { continue }
            // Neighbouring follicles follow a common lock, with finer flyaways
            // on top. The field lives in bind space to stay still during turns.
            let q = root.p
            let lock = sin(42*q.x - 27*q.y + 61*q.z)*cos(31*q.x + 75*q.y - 11*q.z)
            let wave = cos(96*q.z+27*q.y+6*lock)
            let spread = V3(seed.signed()+0.35*wave,seed.signed()+0.814*lock,
                            seed.signed()+0.365*lock+0.37*wave)*fur.scatter
            let tangent = fur.direction - root.n * dot(fur.direction,root.n) * 0.91
            let comb = unit(unit(tangent,fur.direction) + spread)
            var size = fur.length * (0.61 + 0.68*seed.next())
            let guardHair = seed.next()>0.92
            if guardHair { size *= 1.31 }
            let raise = fur.raise * (0.55 + seed.next())
            var end = unit(comb + root.n * max(raise-dot(comb,root.n),0)) * size
            var bend = (root.n*(0.069+0.091*raise) + spread*0.195)*size
            if root.p.y+end.y<0.009 {
                end.y = 0.008-root.p.y
                bend.y = max(bend.y,0)
            }
            let width = fur.radius*(0.59 + 0.72*seed.next())*(guardHair ? 0.73 : 1)
            let glimmer = seed.next()
            let variation = (0.91 + 0.164*seed.next()) + (fur.color.x<0.25 ? 0.48*glimmer*glimmer-0.146 : 0)
            let color = fur.color*variation*(1+0.094*lock+0.041*wave)
            appendHair(root.p-root.n*0.0007,root.n,weight,color,end,bend,width,glimmer)
        }
    }

    func appendHair(_ p: V3, _ n: V3, _ skin: Weights, _ color: V3,
                    _ tip: V3, _ bend: V3, _ width: Float, _ variation: Float) {
        // Sample *after* evaluating each hair to keep random seeds, eyelids
        // and planted roots identical to the full procedural model.
        let i = generatedStrands
        generatedStrands += 1
        guard i.isMultiple(of: strandStep) else { return }
        strands.append(Filament(p:F4(p,Float(skin.a)),n:F4(n,Float(skin.b)),
                                color:F4(color,skin.t),end:F4(tip,width),bend:F4(bend,variation)))
    }

    /// A tapered tube for seams, metal fittings, whisker follicles and toenails.
    func tube(_ divisions: Int, _ sides: Int = 10, material: Material, color: V3,
              guide: V3, line: (Float) -> (V3,Float,Weights)) {
        surface(divisions,sides,material) { u,v in
            let (center,radius,joints) = line(u)
            let along = unit(line(min(1,u+0.001)).0 - line(max(0,u-0.001)).0)
            let a = unit(cross(along,guide),V3(1,0,0))
            let b = cross(a,along)
            return Site(center+radius*(a*cos(tau*v)+b*sin(tau*v)),joints,V3(u,v,0))
        } paint: { _ in Coat(color) }
    }
}
