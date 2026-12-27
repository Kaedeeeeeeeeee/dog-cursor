import Foundation
import simd
import WheatKit

@inline(__always) func shortest(_ angle: Float) -> Float { atan2(sin(angle),cos(angle)) }
@inline(__always) func forward2(_ angle: Float) -> V2 { V2(cos(angle),sin(angle)) }
@inline(__always) func plane(_ point: V3) -> V2 { V2(point.x,point.z) }
@inline(__always) func raised(_ xz: V2, _ height: Float) -> V3 { V3(xz.x,height,xz.y) }
private func wrapped(_ x: Float) -> Float { x-floor(x) }

/// Given a planted pad (or a target on the swing arc), flex the carpus or
/// hock independently. Intersect two spheres for the elbow/stifle instead of
/// scaling the upper and lower segments to a fraction of the chord.
struct ActiveLegs {
    var fold = F4.zero
    var push = F4.zero
    var load = F4.zero
    var crouch: Float = 0

    func solve(_ i: Int, root origin: V3, ankle: V3, paw: V3) -> [V3] {
        let front = i<2
        let sign: Float = i%2==0 ? 1 : -1
        let travel = paw.x-Companion.homes[i].x
        var root = origin
        // Scapular excursion has a longer path than the pelvis. Even in full
        // extension the shoulder remains buried in the ribcage.
        root.x += (front ? 0.235 : 0.119)*limit(travel,-0.85,0.85)
        root.x += (front ? 0.059 : 0.018)*fold[i]
        root.y -= (front ? 0.013 : 0.014)*load[i]
        root.z += sign*(0.012*fold[i]+(front ? 0.035:0)*crouch)
        let upper: Float = front ? 0.510 : 0.554
        let lower: Float = front ? 0.560 : 0.524
        let pastern: Float = front ? 0.229 : 0.321
        let reach = upper+lower
        let line = ankle-root
        let angle = atan2(line.x,-line.y)
        let flex = front ? 0.174 + 0.86*angle - 1.052*fold[i] - 0.249*push[i]
                         : 0.377 + 0.906*angle + 0.313*fold[i] - 0.354*push[i]
        let far = smooth(reach+pastern-0.234,reach+pastern+0.102,length(line))*(1-0.52*fold[i])
        let beta = lerp(flex,angle,far)
        let spread = limit((ankle.z-root.z)*(front ? 0.27 : 0.39),-0.126,0.126)
        let arm = unit(V3(sin(beta),-cos(beta),spread/pastern))
        let wrist = ankle-arm*pastern
        let axis = wrist-root
        let along = unit(axis,V3(0,-1,0))
        let pole = V3(front ? -1:1,0,sign*(0.068+0.202*crouch))
        let direction = unit(pole-along*dot(pole,along),V3(0,0,sign))
        // Give the shoulder a soft end stop before full extension. A tiny
        // residual bend prevents IK pole flips as the line straightens.
        let d = max(0.01,length(axis))
        let give = d-reach+0.019
        let absorb = min(front ? 0.147:0.134,0.5*(give+sqrt(give*give+0.00291)))
        root += along*absorb
        let distance = d-absorb
        let x = 0.5*(distance+(upper*upper-lower*lower)/distance)
        let h2 = upper*upper-x*x
        let offset = sqrt(0.0015+0.5*(h2+sqrt(h2*h2+0.000067)))
        let elbow = root+along*x+direction*offset
        return [root,elbow,wrist,ankle,paw]
    }
}

private struct Pad {
    var location: V2
    var heading: Float
    var phase: Float
    var previousDuty: Float = 0.64
    var age: Float = 1
    var t: Float = 1
    var airTime: Float = 0
    var tempo: Float = 1
    var start = V2.zero
    var bearing: Float = 0
    var goal = V2.zero
    var goalHeading: Float = 0
    var height: Float = 0
    var maxLift: Float = 0
    var pitch: Float = 0
    var fold: Float = 0
    var push: Float = 0
    var loaded: Float = 1
    var recovery = false
    var grounded: Bool { t>=1 }
    // The orthographic desktop foreshortens depth. Account for the
    // difference between projected ground travel and visible body speed.
    var correction = V2.zero
    var unload: Float = 0
    var contact: Bool { grounded && unload == 0 }

    mutating func matchGround(_ excess: V2, wasGrounded: Bool, relative: V2, heading: Float) {
        if !grounded {
            let release = smooth(0,0.38,t)
            correction *= 1-release
            unload *= 1-release
        } else if !wasGrounded {
            correction = .zero
            unload = 0
        } else {
            let target = correction-excess
            let local = rotate2(target,-heading)
            let stance = relative+local
            // A screen-wide chase can consume an entire paw's reach in
            // one tick. Break contact early instead of dragging the sole
            // or stretching an IK chain to follow a distant screen point.
            if unload>0 || length_squared(excess)>0.007 || length_squared(target)>0.065 ||
                abs(stance.y)<0.19 || abs(stance.y)>0.84 || length_squared(stance)>2.60 {
                unload += (0.135-unload)*0.37
                correction *= 0.82
            } else {
                correction = target
            }
        }
    }
}

/// Maintains its own world-space contacts while using Wheat's steering,
/// braking and secondary springs. No edits to the corgi motor are needed.
struct DoudouStride {
    private var pads = [Pad]()
    private var phase: Float = 0.553
    private var gait: Float = 0
    private var race: Float = 0
    private var effort: Float = 0
    private var stopAge: Float = 2
    private var settle: Float = 0
    private var previousSpeed: Float = 0
    private var acceleration: Float = 0
    private var rate: Float = 0
    private var vertical: Float = 0
    private var lateral: Float = 0
    private var incline: Float = 0
    private var pulse: Float = 0
    private var previousRoot: V2
    private var previousHeading: Float
    private var tiptoe: Float = 1
    private var bank: Float = 0
    private var tailDelay: Float = 0
    private var impact: Float = 0
    private(set) var actor = Companion()
    var contacts: [Bool] { pads.map(\.contact) }
    var positions: [V2] { pads.map { $0.location+$0.correction } }

    init(_ m: Motion) {
        previousSpeed = m.speed
        let root = m.position*Companion.stride
        previousRoot = root
        previousHeading = m.heading
        let offsets: [Float] = [0,0.50,0.25,0.75]
        for i in 0..<4 {
            let point = root+rotate2(plane(Companion.homes[i]),m.heading)
            pads.append(Pad(location:point,heading:m.heading,phase:wrapped(phase+offsets[i])))
        }
        actor = Companion(m)
        actor.paws = Companion.homes
        actor.heading = m.heading
        actor.actionLegs = ActiveLegs()
    }

    mutating func translate(_ distance: V2) {
        previousRoot += distance
        for i in pads.indices {
            pads[i].location += distance
            pads[i].start += distance
            pads[i].goal += distance
        }
    }

    mutating func update(_ m: Motion, listen: Float = 0) {
        advance(m, listen: listen, root: m.position*Companion.stride, heading: m.heading)
    }

    /// For a desktop driver with its own travel path. Supply a ground-plane
    /// delta in Companion units per 120 Hz tick, before camera projection.
    /// Rebase here, so callers do not also translate the feet each frame.
    mutating func update(_ m: Motion, listen: Float = 0, displacement: V2, heading: Float) {
        drive(m, listen: listen, apparent: displacement, ground: displacement, heading: heading)
    }

    /// AppKit point delta from the previous centre to the new one (+Y up).
    /// Pass the actual clamped travel, not a target, velocity or pointer.
    mutating func update(_ m: Motion, listen: Float = 0, screenDelta: V2,
                         pointsPerUnit: CGFloat, elevation: Float = 0.23, paceLimit: Float = 8.65,
                         heading: Float? = nil) {
        let apparent = V2(screenDelta.x,-screenDelta.y)/Float(pointsPerUnit)
        let ground = V2(apparent.x,apparent.y/max(0.01,sin(elevation)))
        drive(m, listen: listen, apparent: apparent, ground: ground, heading: heading ?? m.heading, paceLimit: paceLimit)
    }

    private mutating func drive(_ m: Motion, listen: Float, apparent: V2, ground: V2, heading: Float, paceLimit: Float = 8.65) {
        // Excess scene translation (a display warp or an airborne transfer)
        // cannot be taken up by lengthening the legs indefinitely.
        let maxStep = limit(paceLimit,0.10,8.65) * Companion.stride * Motion.dt
        // When the path changes faster than the shoulders can turn, keep
        // the next swing in its lane. The remaining lateral motion still
        // reaches the contact solver below, including the first pivot.
        let stepLength = length(apparent)
        let requested = apparent * (maxStep / max(maxStep,stepLength))
        var step = requested
        var local = rotate2(requested,-heading)
        let crossStep = abs(local.y)-0.024
        if crossStep>0 {
            local.y = copysign(0.024+0.011*crossStep/(0.011+crossStep),local.y)
            step = rotate2(local,heading)
        }
        advance(m, listen: listen, root: previousRoot + step, heading: heading, excess: ground-step)
        translate(-previousRoot)
    }

    private mutating func advance(_ m: Motion, listen: Float, root: V2, heading: Float, excess: V2 = .zero) {
        let dt = Motion.dt
        let delta = root-previousRoot
        let angle = shortest(heading-previousHeading)
        previousRoot = root
        previousHeading = heading
        let travelDistance = length(delta)/Companion.stride
        let speed = travelDistance/dt
        let yawRate = angle/dt
        let turn = abs(yawRate)
        // A pivot moves the sockets even if the centre stands still. Integrate
        // distance, not an idle clock. At a crawl, the step length approaches
        // a small finite value instead of collapsing or marching in place.
        let sweep = abs(angle)*0.873
        let distance = max(travelDistance,sweep)+0.29*min(travelDistance,sweep)
        let pace = distance/dt
        let cadence = 1.023+0.415*min(4.5,pace)+0.23*max(0,pace-4.5)
        let careful = smooth(1.12,0.30,pace)
        let cycleLength = lerp(pace/cadence,0.39+0.26*pace,careful)
        let increment = distance/max(0.001,cycleLength)
        let rateTarget = increment/dt
        let blend: Float = 1-exp(-14*dt)
        acceleration += (limit((speed-previousSpeed)/dt,-28.3,16.8)-acceleration)*blend
        previousSpeed = speed
        rate += (rateTarget-rate)*(1-exp(-26*dt))
        tiptoe += (careful-tiptoe)*blend
        gait += (smooth(1.48,3.04,pace)-gait)*(1-exp(-12.3*dt))
        race += (smooth(4.22,6.43,speed)*smooth(4.2,1.74,turn)-race)*(1-exp(-9.48*dt))
        effort += (smooth(0.012,0.43,pace)-effort)*blend
        let duty = lerp(lerp(0.646+0.137*tiptoe,0.515,gait),0.267,race)
        let moving = pace>0.001
        if moving { stopAge = 0 } else { stopAge += dt }
        if stopAge>0.61 && pads.allSatisfy(\.grounded) {
            phase = 0.553
            for i in pads.indices { pads[i].phase = wrapped(phase+[0,0.5,0.25,0.75][i]) }
        }
        phase = wrapped(phase+increment)
        let offsets: [Float] = [0,0.50+0.398*race,0.25+0.245*gait-0.014*race,0.75+0.245*gait+0.388*race]
        var pose = Companion(m,listen:listen)
        pose.heading = heading
        var legs = ActiveLegs()
        var leftRight: Float = 0
        var foreAft: Float = 0
        var support: Float = 0
        let action = smooth(0.012,0.60,pace)
        let direction = delta/max(length(delta),0.000001)
        var touchdown: Float = 0
        settle = max(0,settle-dt)
        for i in pads.indices {
            let front = i<2
            let sign: Float = i%2==0 ? 1 : -1
            let home = plane(Companion.homes[i])
            let socket = root+rotate2(home,heading)
            var pad = pads[i]
            pad.age += dt
            let wasGrounded = pad.grounded
            let old = pad.phase
            let catchup = shortest((phase+offsets[i]-old-increment)*tau)/tau
            pad.phase = wrapped(old+increment+limit(catchup,-increment*0.38,increment*0.395))
            let lift = old<pad.previousDuty && pad.phase>=duty && pad.phase>=old
            pad.previousDuty = duty
            let offset = rotate2(pad.location-root,-heading)-home
            let displacement = length(offset)
            if pad.grounded {
                let restep = !moving && stopAge>0.045 && settle<=0 && pad.age>=0.096 &&
                    (displacement>0.008 || abs(shortest(heading-pad.heading))>0.068 ||
                     pad.unload>0 || length(pad.correction)>0.008)
                let ready = moving && pad.age>0.057
                let dragged = displacement>0.49+0.064*race && (offset.x<0 || turn>0.45)
                let crossing = (home.y+offset.y)*sign<0.238 && pad.age>0.037 && moving
                // A change of lead can move a lift cue into an ongoing swing.
                // Recover the missed beat over the following steps, never by
                // rephasing a planted foot or jumping an in-flight joint.
                let late = race>0.33 && pad.phase>duty && pad.phase<duty+0.385 && pad.age>0.066
                if restep || crossing || (ready && (lift || dragged || late)) {
                    pad.t = 0
                    pad.recovery = restep
                    pad.start = pad.location
                    pad.bearing = pad.heading
                    pad.age = 0
                    let sync = shortest((pad.phase-duty)*tau)/tau
                    pad.tempo = 1-race*limit(sync*0.84,-0.213,0.141)
                    let duration = limit((1-duty)*pad.tempo/max(0.01,max(rateTarget,rate)),
                                         0.142,lerp(0.297+0.116*tiptoe,0.151,smooth(0.71,4.8,turn)))
                    pad.airTime = restep ? limit(0.13+0.127*displacement,0.13,0.213) : duration
                    pad.maxLift = restep ? min(0.143,0.038+displacement*0.24) :
                       (front ? 0.239+0.075*gait+0.093*race : 0.195+0.064*gait+0.078*race)*(0.39+0.61*action)*(1-0.18*tiptoe)
                    if restep { settle = 0.126 }
                }
            }
            if !pad.grounded {
                // Plan the touchdown beyond the current socket. Freeze the last
                // part of the prediction rather than dragging a contacting toe.
                let rateScale = pad.recovery ? 1 : limit(rate*pad.airTime/((1-duty)*pad.tempo),0.924,1.42)
                let u = min(1,pad.t+dt*rateScale/pad.airTime)
                let lead = (1-u)*pad.airTime/rateScale + (pad.recovery ? 0 : 0.503*duty/max(0.26,max(rateTarget,rate)))
                let prediction = limit(yawRate*lead,-1.28,1.28)
                let advance = limit(speed+acceleration*lead*0.37,0,8.65)
                let bearing = heading+prediction
                let stride = lead*advance*Companion.stride
                let aim = root+rotate2(direction*stride,0.5*prediction)+rotate2(home,bearing)
                let target = pad.recovery && !moving ? socket : aim
                let confidence: Float = (1-exp(-35*dt))*smooth(0.987,0.72,u)
                if pad.t==0 {
                    pad.goal = target
                    pad.goalHeading = bearing
                } else {
                    pad.goal += (target-pad.goal)*confidence
                    pad.goalHeading += shortest(bearing-pad.goalHeading)*confidence
                }
                // The trailing wrist tucks first, then the paw swings through
                // and opens just before contact. Hind toes follow a flatter arc.
                let arc = max(0,sin(.pi*u))
                let swing = arc*arc
                let ramp: Float = 0.302
                let margin = min(u,1-u)
                let edge = margin < ramp ? margin*margin/(2*ramp) : margin-0.5*ramp
                let linear = edge/(1-ramp)
                // A slow forepaw tests the ground: reach early, then lower
                // the toes almost vertically before accepting the weight.
                let probe = front && !pad.recovery ? tiptoe : 0
                let reachTime = u + 0.13*probe*swing
                let travel = lerp(smooth(0,1,reachTime),u<0.5 ? linear : 1-linear,0.83*race)
                let pull = smooth(0,0.346,u)*smooth(0.836,0.34,u)
                let push = smooth(0,0.22,u)*smooth(0.538,0.209,u)
                let amplitude = min(1,pad.maxLift/(front ? 0.21:0.169))
                let fold = pull*amplitude*(1-0.25*probe)
                let angle = front ? -0.697*pull-0.316*push+0.192*smooth(0.56,0.799,u)*smooth(1,0.802,u)
                                  : -0.49*pull-0.64*push+0.11*smooth(0.61,0.824,u)*smooth(1,0.813,u)
                // Smooth extension through suspension, without abruptly reversing
                // the paw's velocity near either end of the stride.
                let biased = (front ? 0.04 : -0.048)*swing
                let power = biased-0.098*sin(tau*u)*arc
                let tuck = (front ? -0.051 : 0.016)*fold+power*race*amplitude
                let outward = (0.039+0.061*smooth(0,5,turn))*amplitude*swing
                var next = pad.start+(pad.goal-pad.start)*travel
                next += rotate2(V2(tuck,outward*sign),heading)
                var relative = rotate2(next-root,-heading)
                // Avoid the other leg's lane on a pivot. These soft limits are
                // only active in flight, so the planted world point is immutable.
                let side = max(0,0.265-relative.y*sign)
                let avoid = smooth(0,0.293,u)
                relative.y += avoid*side*sign
                let dir: Float = front ? 1:-1
                relative.x += avoid*max(0,0.219-relative.x*dir)*dir
                let reach = relative-home
                let stretch = length(reach)
                let allowance = 0.642+0.151*race
                if stretch>allowance {
                    let excess = stretch-allowance
                    let ease = smooth(0,0.283,u)
                    relative -= ease*(excess*excess/(excess+0.09))*reach/stretch
                }
                pad.location = root+rotate2(relative,heading)
                pad.heading = pad.bearing+shortest(pad.goalHeading-pad.bearing)*travel
                pad.pitch = angle*amplitude*(1-0.27*probe)
                let toeLift = 0.213*max(0,-sin(pad.pitch))-0.101*(1-cos(pad.pitch))
                let heelLift = 0.142*max(0,sin(pad.pitch))-0.105*(1-cos(pad.pitch))
                let rise = pad.maxLift*swing*(1+0.281*cos(.pi*u))
                let clearance = max(toeLift,heelLift)+0.026*swing
                let slack = 0.112*arc*amplitude
                pad.height = 0.5*(rise+clearance+sqrt(pow(rise-clearance,2)+slack*slack))
                // Clear the ground at both ends of a gallop. A sin² arc
                // alone leaves the incoming foot less than a pixel above
                // the floor during most of the suspension at desktop size.
                let gather = sin(0.5*Float.pi*min(1,margin/0.192))*smooth(0.44,0.192,margin)
                if !pad.recovery { pad.height += 0.117*race*gather }
                pad.fold = fold
                pad.push = push*amplitude
                pad.t = u
                if u>=1 {
                    if !pad.recovery { touchdown += front ? 0.54 : 0.36 }
                    pad.height=0; pad.pitch=0; pad.fold=0; pad.push=0
                    pad.age=0
                }
            }
            if excess != .zero || pad.correction != .zero || pad.unload != 0 {
                pad.matchGround(excess, wasGrounded: wasGrounded, relative: offset+home, heading: heading)
            }
            pad.loaded += ((pad.contact ? 1:0)-pad.loaded)*(1-exp(-32*dt))
            pads[i] = pad
            legs.fold[i] = pad.fold
            legs.push[i] = pad.push
            legs.load[i] = pad.loaded
            pose.paws[i] = raised(rotate2(pad.location-root+pad.correction,-heading),pad.height+pad.unload)
            pose.toes[i] = pad.pitch
            pose.pawTurns[i] = shortest(pad.heading-heading)
            foreAft += (front ? 1:-1)*pad.loaded
            leftRight += sign*pad.loaded
            support += pad.loaded
        }
        let cycle = phase*tau
        let brake = max(m.braking, smooth(5,24,-acceleration))
        let turnLoad = limit(yawRate/5.83,-1,1)
        bank += (turnLoad-bank)*(1-exp(-15*dt))
        tailDelay += (bank-tailDelay)*(1-exp(-8*dt))
        impact = min(1,impact*exp(-19*dt)+touchdown)
        let sway = leftRight/max(1.4,support)
        let roll = (0.045+0.023*(1-gait)+0.087*tiptoe)*sway
        let rock = 0.023*cos(2*cycle-2.48)*(1-race)
        // Two suspension windows per gallop, separated by fore- and
        // hind-leg compression. Lead the filter by the landing interval.
        let thrust = race*(0.051*sin(cycle+0.72)+0.062*cos(2*cycle+1.62))
        let compression = impact*(0.051+0.025*race)
        let lift = (rock+thrust+(1.78-support)*(0.024+0.046*race)+0.043*race-compression)*effort
        vertical += (lift-vertical)*(1-exp(-32*dt))
        lateral += (roll-lateral)*(1-exp(-17*dt))
        incline += (-(0.076+0.034*tiptoe)*foreAft*effort-incline)*(1-exp(-21*dt))
        pulse += (brake-pulse)*(1-exp(-19*dt))
        let previousBody = pose.body
        let breath = m.pose.breath
        pose.body = Companion.trunk + V3(0.096*pulse-0.0025*max(0,acceleration)+0.061*tiptoe*foreAft*effort,
                     vertical+0.71*breath-0.131*pulse, 1.41*lateral+0.101*bank)
        pose.lengthScale = 1+0.052*race*sin(cycle+0.11)
        pose.spine = incline-0.121*pulse+0.039*effort*cos(cycle-0.67)+0.49*breath
        pose.bend = 0.123*bank+0.92*lateral
        pose.head += pose.body-previousBody
        let neck = 1.059+0.688*pose.spine-0.153*race+0.025*listen
        pose.head.y = pose.body.y+neck-0.569*vertical+0.011*sin(2*cycle)*effort
        pose.head.x += 0.068*race-0.06*pulse
        pose.pitch += 0.362*pose.spine
        let inspect = tiptoe*effort
        pose.head.y -= 0.112*inspect+0.093*race
        pose.head.x += 0.054*inspect
        pose.pitch -= 0.116*inspect+0.071*race
        pose.roll += 0.46*lateral-0.071*bank
        // The ear tips rebound on impact. The tail trails a turn longer
        // than the shoulders and counters the roll of each planted side.
        let flap = effort*(0.127*impact-0.68*vertical)
        pose.ears[0] += V2(flap+0.084*bank,0.081*inspect+0.055*bank)
        pose.ears[1] += V2(flap-0.084*bank,0.065*inspect-0.055*bank)
        pose.wag += 0.98*lateral-0.122*bank
        pose.wagLag += 0.23*tailDelay-0.44*bank
        pose.plume += 0.101*inspect-0.83*vertical+0.135*pulse
        pose.actionLegs = legs
        actor = pose
    }
}

/// A repeatable camera-locked side view. Both editions receive precisely the
/// same 120 Hz path, timestamps and stage marks, including the braking cue.
public struct StrideComparison {
    public static let duration: Double = 4.8
    private let frames: [(Companion,Companion,V2)]
    public init() {
        var motor = Motion(heading:0)
        var steps = DoudouStride(motor)
        var poses = [(Companion,Companion,V2)]()
        for tick in -120..<Int(Self.duration*120) {
            let t = Float(tick)*Motion.dt
            let speed:Float = t < 0.23 ? 0 : t < 1.67 ? 1.44 : t < 2.58 ? 3.10 : t < 3.69 ? 7.67 : 0
            let target = Motion.homeRadius+max(speed/6.4,speed*speed/38)
            motor.step(toward:motor.position+V2(target,0),time:t)
            steps.update(motor)
            if tick>=0 { poses.append((Companion(motor),steps.actor,motor.position*Companion.stride)) }
        }
        frames = poses
    }
    public func frame(at t: Double, revised: Bool) -> PortraitFrame {
        let n = Int((120*t).rounded())
        let item = frames[(n%frames.count+frames.count)%frames.count]
        var f = PortraitFrame()
        f.actor = revised ? item.1 : item.0
        f.ground = item.2
        f.focus = V3(-0.35,1.565,0)
        f.scale = 0.262
        f.elevation = 0.071
        f.focalLength = 200
        return f
    }
}
