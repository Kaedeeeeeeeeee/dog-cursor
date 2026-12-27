import Foundation
import simd
import WheatKit

/// A single deterministic 120 Hz simulation for AppKit, previews and tests.
/// The pointer owns the ball until a press. Between release and handoff the
/// same ball travels through the scene, with the cursor becoming a target.
struct Fetch {
    private(set) var court: TennisCourt
    private(set) var motion: Motion
    private(set) var actor: Companion
    private(set) var phase = Rally.watching
    private(set) var age: Float = 0
    private(set) var ball: V3?
    private(set) var spin: Float = 0
    private(set) var impact: Float = 0
    private(set) var pointer: V2?
    private(set) var press: V2?
    private(set) var dragging = false
    private(set) var carrying = false
    private(set) var retrieved = 0
    private(set) var taps = 0
    private(set) var target: Approach?
    private var toss: Toss?
    private var stride: DoudouStride
    private var returningTo = V2.zero
    private var handoff = V3.zero
    private var tossSpin: Float = 0
    private var startTime: Float = 0
    private var choice: Float = 1
    private var eyes = V2.zero
    private var neck = V2.zero
    private var standstill: Float = 0
    private var attention: Float = 0
    private var wish: Float = 0
    private var charge: Float = 0
    private var load: Float = 0
    private var recovery: (pose: Companion, paws: Bool, elapsed: Float)?
    private let clockPeriod: Int
    private var still = false
    private var tick = 0
    var root: V2 { motion.position*Companion.stride }
    var contacts: [Bool] { stride.contacts }
    var ownsBall: Bool { phase != .watching }

    init(court: TennisCourt, position: V2 = .zero, heading: Float = 0.36, clockPeriod: Int = 12) {
        self.clockPeriod=clockPeriod
        self.court = court
        var m=Motion(position:court.confine(position)/Companion.stride,heading:heading)
        m.step(toward:m.position,time:0)
        motion=m
        stride=DoudouStride(m)
        actor=stride.actor
    }

    /// A mouse move can take over the demo at any point. Keep the motor,
    /// springs, current stance and planted world points, even halfway through
    /// a gallop. Only the authored bow and mouth offset need an exit pose.
    mutating func takeControl(in next: TennisCourt) {
        let braced=phase == .springing || phase == .giving
        if braced || carrying || phase == .pleased {
            recovery=(actor,braced,0)
        }
        reset()
        leave()
        resize(next)
        retrieved=0
        taps=0
    }

    private mutating func releasePose() {
        guard let transition=recovery else { return }
        let previous=transition.pose
        let time=transition.elapsed+Motion.dt
        let end:Float=transition.paws ? 0.373:0.162
        if time>=end {recovery=nil;return}
        recovery?.elapsed=time
        let u=smooth(0,end,time)
        actor.head=lerp(previous.head,actor.head,u)
        actor.pitch=lerp(previous.pitch,actor.pitch,u)
        actor.yaw=lerp(previous.yaw,actor.yaw,u)
        actor.roll=lerp(previous.roll,actor.roll,u)
        actor.smile=lerp(previous.smile,actor.smile,u)
        actor.blink=lerp(previous.blink,actor.blink,u)
        actor.jaw=lerp(previous.jaw,actor.jaw,u)
        guard transition.paws else {return}
        actor.body=lerp(previous.body,actor.body,u)
        actor.spine=lerp(previous.spine,actor.spine,u)
        actor.bow=previous.bow*(1-u)
        actor.actionLegs?.crouch=actor.bow
        actor.plume=lerp(previous.plume,actor.plume,u)
        actor.lengthScale=lerp(previous.lengthScale,actor.lengthScale,u)
        actor.swing=lerp(previous.swing,actor.swing,u)
        for i in 0...1 {
            actor.ears[i]=previous.ears[i]+(actor.ears[i]-previous.ears[i])*u
            let t=smooth(0,0.278,time-Float(i)*0.074)
            let offset=distance(plane(previous.paws[i]),plane(actor.paws[i]))
            let lift=4*t*(1-t)*smooth(0.011,0.464,offset)
            actor.paws[i]=lerp(previous.paws[i],actor.paws[i],t)+V3(0,0.182*lift,0)
            actor.toes[i]=lerp(previous.toes[i],actor.toes[i],t)-0.396*lift
            actor.pawTurns[i]=lerp(previous.pawTurns[i],actor.pawTurns[i],t)
            actor.actionLegs?.fold[i]=(previous.actionLegs?.fold[i] ?? 0)*(1-t)+0.516*lift
            actor.actionLegs?.load[i]=1-lift
        }
    }

    mutating func resize(_ next: TennisCourt) {
        guard court != next else { return }
        let shift=next.confine(root)-root
        motion.translate(shift/Companion.stride)
        stride.translate(shift)
        court=next
        if let p=pointer, p.x<0 || p.y<0 || p.x>=next.size.x || p.y>=next.size.y { leave() }
        if phase == .aiming { leave(); return }
        // Change the camera, not the clock. Move locked contacts and a live
        // bite together if the new window boundary requires a translation.
        if let old=ball { ball=old+raised(shift,0) }
        handoff += raised(shift,0)
        toss?.start += raised(shift,0)
        toss?.end += shift
        returningTo=next.playable(returningTo+shift)
        if var goal=target {
            goal.stop+=shift
            goal.contact+=shift
            if (phase == .carrying || phase == .chasing) && next.confine(goal.stop) != goal.stop {
                goal=Approach(goal.contact,from:root,facing:motion.heading,court:next)
                still=false
                if phase == .chasing {
                    toss?.end=goal.contact
                    fly(age)
                }
            }
            target=goal
        }
    }

    private mutating func set(_ next: Rally) {
        phase=next
        age=0
        still=false
    }
    private mutating func reset() {
        set(.watching)
        ball=nil
        target=nil
        toss=nil
        impact=0
        spin=0
        press=nil
        dragging=false
        carrying=false
    }
    mutating func point(_ p: V2) {
        if let old=pointer {
            if distance(p,old)>0.25 { standstill=0 }
        } else { standstill=0 }
        pointer=p
        if let press, length(p-press)>5 { dragging=true }
    }
    mutating func leave() {
        pointer=nil
        standstill=0
        if phase == .aiming || phase == .handoff { reset() }
    }
    mutating func press(at p: V2) {
        guard phase == .watching || phase == .pleased || phase == .handoff else { return }
        reset()
        point(p)
        press=p
        ball=court.inHand(p,root:root)
        set(.aiming)
    }
    mutating func release(at p: V2) {
        guard phase == .aiming, press != nil, let ball else { return }
        point(p)
        choice *= -1
        let point = dragging ? court.landing(p) : court.playable(plane(ball))
        let approach=Approach(point,from:root,facing:motion.heading,court:court)
        target=approach
        returningTo=court.playable(plane(ball))
        if length(returningTo-approach.contact)<2.9 {
            let side:Float = approach.contact.x>0 ? -1:1
            returningTo=court.playable(V2(side*(court.extent.x+1.32),0.45))
        }
        self.press=nil
        toss=Toss(start:ball,end:approach.contact,court:court,throwing:dragging)
        startTime=0
        tossSpin=spin
        set(.chasing)
    }
    mutating func retarget(at p: V2) {
        guard phase == .carrying else { return }
        point(p)
        returningTo=court.landing(p)
        target=Approach(returningTo,from:root,facing:motion.heading,court:court)
        still=false
    }
    mutating func quickThrow() {
        guard phase == .watching || phase == .pleased || phase == .handoff else { return }
        let side: Float = root.x>0 ? -1:1
        let far=min(court.extent.x+1.42,court.compact ? 12.4:5.17)
        let origin=V3(-side*far,1.422,0.465)
        let end=V3(side*far,TennisBall.radius,0.296)
        let hand=pointer
        press(at:court.project(origin))
        release(at:court.project(end))
        pointer=hand
    }

    var guide: Toss? {
        guard phase == .aiming, dragging, let ball, let pointer else { return nil }
        let dest = Approach(court.landing(pointer),from:root,facing:motion.heading,court:court)
        return Toss(start:ball,end:dest.contact,court:court,throwing:true)
    }

    private mutating func fly(_ seconds: Float) {
        guard let toss else { return }
        let p=toss.sample(seconds)
        ball=p.point
        spin=tossSpin+p.rotation
        impact=p.impact
    }

    private mutating func travelAim(_ spot: Approach) -> V2 {
        let offset=spot.stop-root
        let distance=length(offset)
        let r=Motion.homeRadius
        if distance<0.066 { still=true }
        if still && distance>0.146 { still=false }
        if still {
            return motion.position+(r-0.046)*forward2(spot.bearing)
        }
        return spot.stop/Companion.stride + r*offset/max(distance,0.0001)
    }
    private func arrived(_ spot: Approach) -> Bool {
        let error = abs(shortest(spot.bearing-motion.heading))
        return length(spot.stop-root)<0.105 && error<0.031 && motion.speed<0.08 &&
               abs(motion.turnRate)<0.27 && stride.contacts.allSatisfy{$0}
    }

    private mutating func drive() {
        var aim = motion.position
        let follow = phase == .watching
        if recovery?.paws == true {
            // Wait for the two reaching paws to return before yawing away.
            aim=motion.position
        } else if follow, let pointer {
            let point=court.unproject(pointer)
            let delta=plane(point)-root
            let d=length(delta)
            let direction=delta/max(d,0.0001)
            if d>0.061 {
                let radius:Float = court.compact ? 2.57:2.09
                let pos=court.confine(plane(point)-min(d,radius)*direction)
                let residual=pos-root
                let v=length(residual)
                if v>0.069 {
                    aim=pos/Companion.stride+Motion.homeRadius*residual/v
                } else {
                    aim=motion.position+min(d,Motion.homeRadius-0.01)*direction
                }
            }
        } else if phase == .aiming, let ball {
            let offset = plane(ball)-root
            if length_squared(offset)>0.068 {
                aim=motion.position+normalize(offset)*(Motion.homeRadius-0.18)
            }
        } else if let target, (phase == .chasing && age>0.127) || phase == .carrying {
            aim=travelAim(target)
        }
        let time=Float(tick%(clockPeriod*Motion.hz))*Motion.dt*(12/Float(clockPeriod))
        motion.step(toward:aim,time:time,focus:0,interest:attention,boundary:court.limits)
        stride.update(motion,listen:attention)
        actor=stride.actor
    }

    private mutating func look() {
        let active = ball ?? pointer.map{court.unproject($0)}
        let dt=Motion.dt
        let look = active == nil || carrying ? 0 as Float:1
        let wait = smooth(0.14,0.81,standstill)
        attention += (look*wait-attention)*(1-exp(-7*dt))
        var gaze=V2.zero
        if let active, !carrying {
            let a=rotate2(plane(active)-root,-actor.heading)
            let pan=shortest(atan2(a.y,a.x))
            let dz=active.y-actor.head.y
            let elev=atan2(dz,max(0.13,length(a)-0.40))
            gaze=V2(limit(pan*0.856,-1.05,1.05),limit(elev*0.748,-0.676,0.507))
        }
        eyes += (gaze-eyes)*(1-exp(-29*dt))
        neck += (gaze-neck)*(1-exp(-9.41*dt))
        wish += (look-wish)*(1-exp(-12*dt))
        let lag=eyes-neck
        actor.yaw=lerp(actor.yaw,neck.x,wish*0.81)
        actor.pitch=lerp(actor.pitch,neck.y+0.017,wish*0.83)
        actor.glance += (V2(limit(1.51*eyes.x+lag.x*1.18,-1,1),
                            limit(1.28*eyes.y+lag.y*1.23,-1,1))-actor.glance)*wish
        actor.head.z=lerp(actor.head.z,0.284*sin(actor.yaw),wish)
        actor.head.y += 0.136*neck.y*wish
        let t=Float(tick)*dt
        let wag=sin(t*tau*2.5)
        let happy = max(phase == .pleased ? 1 : 0,0.63*attention)
        actor.wag += 0.219*happy*wag
        actor.wagLag += 0.19*happy*sin(t*tau*2.5-0.716)
        actor.ears[0].x += 0.19*lag.y-0.17*lag.x
        actor.ears[1].x += 0.22*lag.y+0.163*lag.x
        actor.roll = limit(actor.roll+choice*attention*0.108,-0.349,0.349)
        actor.smile = limit(actor.smile+0.47*happy)
        charge += ((phase == .aiming ? 1:0)-charge)*(1-exp(-11.8*dt))
        let nearby = (phase == .chasing && motion.speed<0.51 && age>0.31) ? Float(1) : 0
        load += (nearby-load)*(1-exp(-9.32*dt))
        let ready=0.81*load+charge
        actor.spine -= 0.131*ready
        actor.body.y -= 0.075*ready
        actor.head.y -= 0.179*ready
        actor.roll += 0.062*charge
        actor.wagLag += 0.271*load*wag
        if phase == .pleased {
            let k=smooth(0.05,0.36,age)*smooth(0.828,0.557,age)
            actor.roll += 0.207*k*choice
            actor.pitch += 0.189*k
            actor.blink = max(actor.blink,Showcase.eyelids(age,[0.171]))
        }
    }

    private mutating func hold(_ intensity: Float) {
        actor.jaw=intensity
        actor.smile=lerp(actor.smile,0.142,intensity)
        actor.pitch=lerp(actor.pitch,-0.036+actor.spine*0.32,intensity)
        actor.yaw *= 1-0.29*intensity
        actor.roll *= 1-0.535*intensity
        actor.head.y -= 0.114*intensity
    }

    /// A play bow with the weight on the hind feet. Each front foot leaves its
    /// original contact, lands beside the ball, then steps back independently.
    private mutating func bow(toward contact: V3, dropping: Bool) {
        let t=age
        let grab = !dropping && dragging
        let bite = dropping ? smooth(0.495,0.358,t) : (grab ? smooth(0.309,0.536,t) : 0)
        hold(bite)
        Self.playBow(&actor, at:t, root:root, contact:contact, dropping:dropping)
    }

    // The desktop dog borrows the gesture without owning or relocating a ball.
    static func playBow(_ actor: inout Companion, at t: Float, root: V2, contact: V3, dropping: Bool) {
        let lower = dropping ? smooth(0.0,0.445,t)*smooth(0.976,0.519,t)
                             : smooth(0.196,0.604,t)*smooth(1.191,0.718,t)
        let wind = dropping ? 0 : smooth(0,0.116,t)*smooth(0.282,0.123,t)
        let arc = dropping ? 0 : smooth(0.109,0.296,t)*smooth(0.514,0.281,t)
        let impact = dropping ? 0 : smooth(0.39,0.491,t)*smooth(0.729,0.514,t)
        actor.bow=lower
        actor.actionLegs?.crouch=lower
        actor.body += V3(0.192*lower+0.096*arc-0.107*wind,
                         -0.267*lower-0.105*wind+0.082*arc-0.031*impact,0)
        actor.spine += -0.364*lower+0.121*arc-0.083*wind
        actor.lengthScale += 0.032*lower
        actor.head += V3(0.111*arc-0.122*wind,0.158*arc-0.197*wind,0)
        actor.swing += 0.48*arc-0.44*impact
        actor.plume += 0.377*lower
        actor.roll *= 1-0.92*lower
        actor.pitch = lerp(actor.pitch,dropping ? -0.67:-0.762,lower)
        let local = rotate2(plane(contact)-root,-actor.heading)
        actor.yaw = lerp(actor.yaw,atan2(local.y,local.x),lower)
        actor.glance *= 1-0.87*lower
        // Fix the bite point while the lid, collar, chest and feet continue to move.
        let reach = raised(local,contact.y)-(actor.mouth-actor.head)
        actor.head = lerp(actor.head,reach,lower)
        actor.ears[0].x += 0.27*arc-0.292*impact
        actor.ears[1].x += 0.23*arc-0.257*impact
        actor.ears[0].y -= 0.113*lower
        actor.ears[1].y -= 0.082*lower
        actor.blink=max(actor.blink,Showcase.eyelids(t,dropping ? [0.52] : [0.158,0.642]))
        for i in 0...1 {
            let sign: Float = i==0 ? 1:-1
            let arrive = dropping ? smooth(0.018+0.122*Float(i),0.307+0.106*Float(i),t)
                                  : smooth(0.109+0.048*Float(i),0.433+0.046*Float(i),t)
            let depart = dropping ? smooth(0.543+0.147*Float(i),0.828+0.142*Float(i),t)
                                  : smooth(0.733+0.123*Float(i),1.052+0.125*Float(i),t)
            let reach = arrive*(1-depart)
            let up=4*reach*(1-reach)
            let paw = actor.paws[i]
            let x = (dropping ? 1.313 : 1.54) + 0.037*sign
            actor.paws[i]=lerp(paw,V3(x,0,sign*(dropping ? 0.43:0.372)),reach)
            actor.paws[i].y += up*(dropping ? 0.179:(t<0.64 ? 0.382:0.273))
            actor.toes[i] = -0.463*up
            actor.pawTurns[i] += sign*0.147*reach
            actor.actionLegs?.fold[i]=up*0.718
            actor.actionLegs?.load[i]=1-up
        }
    }

    mutating func step() {
        tick += 1
        age += Motion.dt
        standstill += Motion.dt
        impact=0
        if phase == .chasing { fly(age) }
        drive()
        look()
        releasePose()
        switch phase {
        case .watching, .aiming:
            break
        case .chasing:
            if let target, let toss, age>toss.span, arrived(target) {
                set(.springing)
            }
        case .springing:
            guard let target else { reset(); return }
            let contact = raised(target.contact,TennisBall.radius)
            bow(toward:contact,dropping:false)
            if age>=0.616 {
                if dragging {
                    carrying=true
                    ball=actor.mouthPosition(at:root)
                } else {
                    if startTime==0 {
                        let end = court.playable(target.contact+rotate2(V2(0.688,0.464*choice),motion.heading))
                        toss = Toss(start:contact,end:end,court:court,throwing:false,tap:true)
                        startTime=age
                        tossSpin=spin
                        taps+=1
                    }
                    fly(age-startTime)
                }
                impact=max(impact,smooth(0.866,0.616,age))
            }
            if age>=1.207 {
                if dragging {
                    self.target=Approach(returningTo,from:root,facing:motion.heading,court:court)
                    set(.carrying)
                } else { set(.pleased) }
            }
        case .carrying:
            hold(1)
            ball=actor.mouthPosition(at:root)
            if let target, age>0.163, arrived(target) { set(.giving) }
        case .giving:
            guard let target else { reset(); return }
            let contact=raised(target.contact-0.199*forward2(target.bearing),0.412)
            bow(toward:contact,dropping:true)
            if carrying {
                ball=actor.mouthPosition(at:root)
                if age>=0.445, let ball {
                    carrying=false
                    retrieved+=1
                    startTime=age
                    tossSpin=spin
                    toss=Toss(start:ball,end:target.contact,court:court,throwing:false,tap:true)
                }
            } else { fly(age-startTime) }
            if age>=max(0.997,startTime+(toss?.span ?? 0)) { set(.pleased) }
        case .pleased:
            if !dragging && startTime>0 { fly(1.207+age-startTime) }
            if age>0.865, let ball, pointer != nil {
                handoff=ball
                set(.handoff)
            }
        case .handoff:
            guard let pointer else { reset(); return }
            let a=smooth(0,0.374,age)
            ball=lerp(handoff,court.inHand(pointer,root:root),a)+V3(0,0.713*4*a*(1-a),0)
            if age>=0.374 {reset()}
        }
    }

    func frame(showPointer: Bool = false) -> PortraitFrame {
        var f=court.frame(actor,at:root)
        guard let point = ball ?? (showPointer ? pointer.map {court.inHand($0,root:root)} : nil) else {return f}
        let offset=raised(root,0)
        var toy=TennisBall(point:point-offset,spin:spin)
        toy.held=carrying
        toy.impact=impact
        if let preview=guide {
            toy.mark=preview.end-root
            toy.guide=(1...13).map{preview.sample(preview.duration*Float($0)/14).point-offset}
        } else if phase == .chasing, let target, let toss, age<toss.duration {
            toy.mark=target.contact-root
        }
        if phase == .carrying, let target {
            toy.mark=target.contact-root
        }
        let contact = phase == .springing ? smooth(0.958,0.656,age)*smooth(0.56,0.615,age) : 0
        toy.highlight=max(contact,phase == .pleased ? smooth(0.335,0,age):0)
        if court.compact {
            let small = carrying ? 1.723 as Float:2.73
            toy.scale=lerp(small,1.58,actor.bow)
        }
        if !showPointer {
            // The hardware pointer is measured in points and the ball in scene
            // units. Match them at both ends of a live throw, even on resize.
            let hand: Float
            switch phase {
            case .aiming: hand=1
            case .chasing: hand=smooth(0.207,0,age)
            case .handoff:
                hand=smooth(0.047,0.374,age)
                toy.spin-=shortest(spin)*hand
            default: hand=0
            }
            if hand>0 {
                let side=Float(court.compact ? TennisPointer.small:TennisPointer.full)
                let apparent=side*TennisPointer.fill/(court.k*TennisBall.radius)
                toy.scale=lerp(toy.scale,apparent,hand)
                // Floor clamping for an oversized ball must not move its hot spot.
                let clearance=max(0,TennisBall.radius*toy.scale-toy.point.y)
                toy.point.z+=clearance*hand/tan(TennisCourt.angle)
            }
        }
        f.ball=toy
        return f
    }
}
