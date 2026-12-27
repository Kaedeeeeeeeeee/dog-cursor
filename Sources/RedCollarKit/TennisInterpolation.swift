import Foundation
import simd
import WheatKit

extension PortraitFrame {
    /// The solver always runs at 120 Hz. Sample the interval under the actual
    /// display timestamp, especially at 1.29× in compact play. Interpolating
    /// transforms would shrink rotating limbs, so interpolate contacts and
    /// joint controls, then solve and skin a fresh pose at the requested time.
    mutating func interpolate(to next: PortraitFrame, fraction t: Float) {
        guard let a=ground, let b=next.ground, var legs=actor.actionLegs,
              let nextLegs=next.actor.actionLegs else { return }
        let p=actor, q=next.actor
        func mix2(_ a: V2,_ b: V2) -> V2 { a+(b-a)*t }
        ground=mix2(a,b)
        anchor=mix2(anchor,next.anchor)
        actor.heading=p.heading+shortest(q.heading-p.heading)*t
        actor.head=lerp(p.head,q.head,t)
        actor.body=lerp(p.body,q.body,t)
        actor.spine=lerp(p.spine,q.spine,t)
        actor.bend=lerp(p.bend,q.bend,t)
        actor.breathing=lerp(p.breathing,q.breathing,t)
        actor.lengthScale=lerp(p.lengthScale,q.lengthScale,t)
        actor.yaw=lerp(p.yaw,q.yaw,t)
        actor.pitch=lerp(p.pitch,q.pitch,t)
        actor.roll=lerp(p.roll,q.roll,t)
        actor.blink=lerp(p.blink,q.blink,t)
        actor.smile=lerp(p.smile,q.smile,t)
        actor.glance=mix2(p.glance,q.glance)
        actor.ears[0]=mix2(p.ears[0],q.ears[0])
        actor.ears[1]=mix2(p.ears[1],q.ears[1])
        actor.jaw=lerp(p.jaw,q.jaw,t)
        actor.bow=lerp(p.bow,q.bow,t)
        actor.wag=lerp(p.wag,q.wag,t)
        actor.wagLag=lerp(p.wagLag,q.wagLag,t)
        actor.plume=lerp(p.plume,q.plume,t)
        actor.swing=lerp(p.swing,q.swing,t)
        for i in 0..<4 {
            let u=rotate2(plane(p.paws[i]),p.heading)
            let v=rotate2(plane(q.paws[i]),q.heading)
            // Translation cancels in this world-aligned interpolation.
            let pad=rotate2(mix2(u,v),-actor.heading)
            actor.paws[i]=raised(pad,lerp(p.paws[i].y,q.paws[i].y,t))
            actor.toes[i]=lerp(p.toes[i],q.toes[i],t)
            actor.pawTurns[i]=p.pawTurns[i]+shortest(q.pawTurns[i]-p.pawTurns[i])*t
        }
        legs.fold+=(nextLegs.fold-legs.fold)*t
        legs.load+=(nextLegs.load-legs.load)*t
        legs.push+=(nextLegs.push-legs.push)*t
        legs.crouch=lerp(legs.crouch,nextLegs.crouch,t)
        actor.actionLegs=legs
        if var toy=ball, let future=next.ball {
            toy.point=toy.held && future.held ? actor.mouthPosition(at:.zero) : lerp(toy.point,future.point,t)
            toy.impact=lerp(toy.impact,future.impact,t)
            toy.highlight=lerp(toy.highlight,future.highlight,t)
            toy.scale=lerp(toy.scale,future.scale,t)
            toy.spin+=shortest(future.spin-toy.spin)*t
            ball=toy
        }
    }
}
