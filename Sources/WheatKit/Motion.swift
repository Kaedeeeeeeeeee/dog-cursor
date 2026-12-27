import Foundation
import simd

private struct Spring {
    var x: Float = 0
    var velocity: Float = 0
    mutating func step(_ target: Float, _ frequency: Float, _ damping: Float, _ dt: Float) -> Float {
        let w = tau*frequency
        velocity += (w*w*(target-x)-2*damping*w*velocity)*dt
        x += velocity*dt
        return x
    }
}

private func unit(_ angle: Float) -> V2 { V2(cos(angle),sin(angle)) }
private func approach(_ a: Float, _ b: Float, _ distance: Float) -> Float { a+clamp(b-a,-distance,distance) }
private func mixf(_ a: Float, _ b: Float, _ t: Float) -> Float { a+(b-a)*t }
private func wrap01(_ x: Float) -> Float { x-floor(x) }

public enum Action: String, CaseIterable {
    case idle = "待机"
    case walking = "慢走"
    case trotting = "小跑"
    case galloping = "奔跑"
    case braking = "急停"
    case turning = "回头"
}

public struct Foot {
    public fileprivate(set) var position: V2
    public fileprivate(set) var height: Float = 0
    public fileprivate(set) var angle: Float
    public fileprivate(set) var pitch: Float = 0
    public var planted: Bool { progress >= 1 }
    fileprivate var progress: Float = 1
    fileprivate var phase: Float
    fileprivate var origin = V2.zero
    fileprivate var originAngle: Float = 0
    fileprivate var target = V2.zero
    fileprivate var timer: Float = 0
    fileprivate var duration: Float = 0
    fileprivate var clearance: Float = 0
    fileprivate var leadTime: Float = 0
    fileprivate var recovering: Bool = false
}

/// Across a large window, 48-point paws would otherwise need dozens of
/// strides to catch up. A single airborne bound keeps takeoff and landing
/// physical instead of dragging planted feet or fast-forwarding every joint.
private struct Bound {
    var start: V2
    var end: V2
    var initialYaw: Float
    var bearing: Float
    var pose: DogPose
    var duration: Float
    var age: Float = 0
}
public struct Motion {
    public static let hz = 120
    public static let dt: Float = 1.0/Float(hz)
    public static let homeRadius: Float = 2.18
    public static let sockets = [V2(0.737,0.345),V2(0.737,-0.345),V2(-0.783,0.378),V2(-0.783,-0.378)]
    public private(set) var position: V2
    public private(set) var heading: Float
    public private(set) var speed: Float = 0
    public private(set) var turnRate: Float = 0
    public private(set) var feet: [Foot]
    public private(set) var pose = DogPose()
    public private(set) var action = Action.idle
    public private(set) var phase: Float = 0.535
    public private(set) var braking: Float = 0
    private var looking = Spring()
    private var tilting = Spring()
    private var nodding = Spring()
    private var leftEar = Spring()
    private var rightEar = Spring()
    private var inertialYaw = Spring()
    private var weightShift = Spring()
    private var tail = Spring()
    private var stopAge: Float = 2
    private var gait: Float = 0
    private var racing: Float = 0
    private var travel: Float = 0
    private var turnBias: Float = 1
    private var settleTimer: Float = 0
    private var flight: Bound?
    public var airborne: Bool { flight != nil }

    public init(position: V2 = .zero, heading: Float = 0.35) {
        self.position = position
        self.heading = heading
        feet = Self.sockets.enumerated().map { i,point in
            Foot(position:position+rotate(point,by:heading),angle:heading,phase:wrap01([0.535,1.035,0.785,1.285][i]))
        }
        pose.heading = heading
    }

    public mutating func translate(_ distance: V2) {
        position += distance
        if var leap=flight {
            leap.start += distance
            leap.end += distance
            flight=leap
        }
        for i in feet.indices {
            feet[i].position += distance
            feet[i].origin += distance
            feet[i].target += distance
        }
    }

    /// The driver advances on a fixed 120 Hz clock. The UI can render at
    /// another cadence without changing touchdown timing, springs or steering.
    public mutating func step(toward target: V2, time: Float, focus: Float = 0,
                              interest: Float = 0, boundary: SIMD4<Float>? = nil, allowBound: Bool = false) {
        let dt = Self.dt
        let delta = target-position
        let range = length(delta)
        var bearing = range>0.15 ? angularDelta(atan2(delta.y,delta.x)-heading) : 0
        if abs(bearing)<2.70 && abs(bearing)>0.10 { turnBias = bearing>0 ? 1 : -1 }
        if abs(bearing)>2.91 && abs(turnRate)>0.6 { bearing=turnBias*abs(bearing) }
        let advance = max(0,range-Self.homeRadius)
        if allowBound && flight==nil && advance>9.25 && abs(bearing)<0.20 && speed>3.58 {
            let shift = delta*((advance-1.66)/range)
            let across = length(shift*V2(1,0.30))
            flight=Bound(start:position,end:position+shift,initialYaw:heading,bearing:bearing,
                         pose:pose,duration:0.35+min(0.51,across/128))
        }
        if var leap=flight {
            leap.age += dt
            if !allowBound { leap.age=leap.duration; leap.end=position }
            if let b=boundary {
                leap.end=V2(clamp(leap.end.x,b.x,b.z),clamp(leap.end.y,b.y,b.w))
                leap.start=V2(clamp(leap.start.x,b.x,b.z),clamp(leap.start.y,b.y,b.w))
            }
            bound(leap,time:time,top:boundary?.y)
            return
        }
        let alignment = ease(1.41,0.26,abs(bearing))
        let maxSpeed: Float = 8.65
        let speedTarget = min(maxSpeed,min(sqrt(2*19.0*advance),6.4*advance))*alignment
        let before = speed
        speed = approach(speed,speedTarget,(speedTarget > speed ? 16.8 : 28.3)*dt)
        if speed < 0.022 && advance < 0.01 { speed = 0 }
        let steer = (1.0-0.87*ease(2.1,6.5,speed)*ease(0.73,2.27,abs(bearing)))
        let desiredTurn = clamp(bearing*9.1,-5.83,5.83)*steer
        turnRate = approach(turnRate,desiredTurn,32.1*dt)
        if abs(bearing)<0.001 && abs(turnRate)<0.1 { turnRate=0 }
        heading = angularDelta(heading+turnRate*dt)
        position += unit(heading)*(speed*dt)
        if let b = boundary {
            let adjusted = V2(clamp(position.x,b.x,b.z),clamp(position.y,b.y,b.w))
            if length_squared(adjusted-position)>0.000001 {
                let attempted = position - unit(heading)*(speed*dt)
                speed = min(speed,length(adjusted-attempted)/dt)
                position = adjusted
            }
        }
        let acceleration = clamp((speed-before)/dt,-28.3,16.8)
        let load = weightShift.step(-acceleration/28.3,3.05,0.58,dt)
        braking = min(1,max(0,load))
        let turn = abs(turnRate)
        let pace = max(speed,turn*0.84)+0.24*min(speed,turn*0.84)
        if pace > 0.26 { stopAge = 0 } else { stopAge += dt }
        travel += (ease(0.04,0.87,pace)-travel)*(1-exp(-16*dt))
        gait = approach(gait,ease(1.41,2.98,pace),4.6*dt)
        racing = approach(racing,ease(4.1,6.6,speed)*ease(4.0,1.2,turn),3.2*dt)
        let frequency = 1.06+0.474*min(6.45,pace)+0.13*max(0,pace-6.45)
        let duty = mixf(mixf(0.625,0.475,gait),0.302,racing)
        let dtPhase = dt*frequency*ease(0.035,0.74,pace)
        if stopAge > 0.52 && travel < 0.002 {
            // A stationary, fully settled dog always starts on the same lead.
            phase=0.535
            for i in 0..<4 { feet[i].phase = wrap01(phase+[0,0.5,0.25,0.75][i]) }
        }
        phase = wrap01(phase+dtPhase)
        placeFeet(dtPhase:dtPhase,frequency:frequency,duty:duty,pace:pace,acceleration:acceleration)
        if braking>0.41 && before>0.625 { action = .braking }
        else if turn>1.24 && speed<3.6 { action = .turning }
        else if speed>4.85 { action = .galloping }
        else if speed>2.02 { action = .trotting }
        else if pace>0.20 { action = .walking }
        else { action = .idle }
        animate(time:time,bearing:bearing,focus:focus,interest:interest,load:load)
    }

    private mutating func bound(_ leap: Bound,time:Float,top:Float?) {
        let t=min(1,leap.age/leap.duration)
        let curve=0.18*t+0.82*ease(0,1,t)
        let wave=4*t*(1-t)
        position=leap.start+(leap.end-leap.start)*curve
        let headroom = top.map { max(0.24,(position.y-$0)*0.27) } ?? 2.5
        let lift=wave*min(0.49+leap.duration*1.25,headroom)
        heading=angularDelta(leap.initialYaw+leap.bearing*curve)
        turnRate=0
        speed=4.17+2.37*wave
        phase=wrap01(0.73+0.29*t)
        action = .galloping
        travel=1
        gait=1
        racing=0.2+0.74*wave
        braking=0
        for i in 0..<4 {
            let sign:Float = i<2 ? 1 : -1
            let start=leap.pose.paws[i]
            let socket=Self.sockets[i]
            let spread=V2(sign*wave*0.37,0)
            let foot=V2(start.x,start.z)+(socket-V2(start.x,start.z))*ease(0,0.49,t)+spread
            feet[i].position = position + rotate(foot,by:heading)
            feet[i].angle = heading
            feet[i].progress=t
            feet[i].timer=0
            feet[i].height=lift+start.y*ease(0.40,0,t)+0.091*wave
            feet[i].pitch=(1-t)*leap.pose.toePitch[i]+(i<2 ? 0.2 : -0.5)*wave
            feet[i].phase=wrap01(phase+[0,0.5,0.5,0][i])
        }
        animate(time:time,bearing:0,focus:0.20,interest:0,load:0)
        let arc=0.204*sin(t*tau)
        pose.spinePitch += arc
        pose.torso.y += lift-0.100*(1-wave)
        pose.head.y += lift+0.73*arc-0.103*(1-wave)
        pose.headPitch += arc*0.71
        flight = t>=1 ? nil : leap
    }

    private mutating func placeFeet(dtPhase: Float, frequency: Float, duty: Float, pace: Float, acceleration: Float) {
        let dt = Self.dt
        let offsets: [Float] = [0,0.5+0.378*racing,0.25+0.25*gait-0.018*racing,0.75+0.25*gait+0.335*racing]
        let travelAxis = unit(heading)
        settleTimer = max(0,settleTimer-dt)
        for i in 0..<4 {
            let home = Self.sockets[i]
            let socket = position + rotate(home,by:heading)
            let offset = feet[i].position-socket
            let distance = length(offset)
            let old = feet[i].phase
            let sync = angularDelta((phase+offsets[i]-old-dtPhase)*tau)/tau
            let next = wrap01(old+dtPhase+clamp(sync,-dtPhase*0.48,dtPhase*0.5))
            feet[i].phase = next
            feet[i].timer += dt
            if feet[i].planted {
                let moving = pace>0.13
                let due = old<duty && next>=duty && next>=old
                let strained = distance>0.515 && (dot(travelAxis,offset)<0 || abs(turnRate)>0.6)
                let regular = moving && (due || strained) && feet[i].timer>0.043
                let reset = !moving && settleTimer<=0 && (distance>0.003 || abs(angularDelta(heading-feet[i].angle))>0.118)
                guard regular || reset else { continue }
                feet[i].progress=0
                feet[i].origin=feet[i].position
                feet[i].originAngle=feet[i].angle
                feet[i].timer=0
                feet[i].recovering=reset
                feet[i].duration = reset ? clamp(0.103+0.095*distance,0.10,0.161) : clamp((1-duty)/frequency,0.116,0.275)
                feet[i].clearance = reset ? min(0.123,0.055+distance*0.14) :
                    (0.125+0.034*gait+0.044*racing)*(i<2 ? 1 : 0.85)
                feet[i].leadTime = reset ? 0 : 0.5*duty/frequency
                if reset { settleTimer=0.084 }
            }
            let duration = feet[i].duration
            let swing = min(1,feet[i].progress+dt/duration)
            feet[i].progress=swing
            let lead = (1-swing)*duration+feet[i].leadTime
            let predictedTurn = clamp(turnRate*lead,-1.18,1.18)
            let stride = lead*clamp(speed+acceleration*lead*0.32,0,8.65)
            let direction = unit(heading+predictedTurn*0.50)
            var destination = position+direction*stride+rotate(home,by:heading+predictedTurn)
            if feet[i].recovering && pace < 0.13 { destination = socket }
            if feet[i].timer==0 {
                feet[i].target=destination
            } else {
                let blend = min(1,dt*(22+12*swing))
                feet[i].target += (destination-feet[i].target)*blend
            }
            let fastArc = swing*swing*swing*(10+swing*(-15+6*swing))
            let travelCurve = mixf(ease(0,1,swing),fastArc,racing)
            var foot = feet[i].origin+(feet[i].target-feet[i].origin)*travelCurve
            let local = rotate(foot-position,by:-heading)-home
            // Very late corrections during reversals affect only airborne paws.
            let limit: Float = 0.625+0.085*racing
            let stretch = length(local)
            if stretch>limit && swing>0.16 {
                foot = socket + rotate(local*(limit/stretch),by:heading)
            }
            feet[i].position = foot
            let arc = max(0,sin(Float.pi*swing))
            feet[i].height = feet[i].clearance*arc*sqrt(arc)
            feet[i].angle = feet[i].originAngle + angularDelta(heading+turnRate*feet[i].leadTime-feet[i].originAngle)*travelCurve
            feet[i].pitch = -sin(tau*swing)*arc*(feet[i].recovering ? 0.11 : 0.39+0.26*racing)
            if swing>=1 {
                feet[i].height=0
                feet[i].pitch=0
                feet[i].timer=0
            }
        }
    }

    private mutating func animate(time: Float, bearing: Float, focus: Float, interest: Float, load: Float) {
        let dt = Self.dt
        let t = time*tau
        let phaseAngle = tau*phase
        let cycle = cos(2*(phaseAngle-1.19+0.30*racing))
        let sway = sin(phaseAngle-0.27)
        let lift = (-cycle*(0.026+0.033*gait+0.031*racing)-0.036*racing*cos(phaseAngle+0.18))*travel
        let breath = sin(t*5/12)
        let walkRock = (1-gait)*0.041*sin(phaseAngle+0.37)
        let sprint = racing*0.135*cos(phaseAngle+1.18)
        let turn = turnRate/5.83
        let headTurn = clamp(bearing*0.65+turn*0.44,-1.02,1.02)
        let glance = clamp(angularDelta(Float.pi/2-heading),-0.965,0.965)*ease(-1,-0.74,sin(heading))
        let lookingAtCamera = 0.29+0.14*(1-travel)+0.30*interest
        let headYaw = looking.step(headTurn+glance*lookingAtCamera*(1-ease(0.08,1.0,abs(headTurn))),
                                   3.38,0.79,dt)
        let fresh = exp(-4*stopAge)*sin(stopAge*13)
        let curious = (0.145*sin(t/4+0.47)+0.095*sin(t*5/12+1.4))*(1-travel)
        let headRoll = tilting.step(curious-0.132*turn-0.095*interest+0.042*travel*sway,2.86,0.63,dt)
        let pitchGoal = 0.109+focus*0.225-0.11*travel-0.045*racing-0.21*load+0.09*fresh
        let nod = nodding.step(pitchGoal,3.52,0.58,dt)
        let inertial = inertialYaw.step(-turn,3.67,0.48,dt)
        let lag = inertial+turn
        let tuck = 0.075*gait+0.40*racing-0.53*load+0.10*travel*cycle
        let flick = exp(-20*pow(sin(t/6-0.82),2))*sin(4*t+0.23)
        let lEar = leftEar.step(tuck+0.39*lag+0.40*flick,5.1,0.42,dt)
        let rEar = rightEar.step(tuck-0.36*lag-0.08*flick+0.036*breath,4.57,0.45,dt)
        let wag = sin(t*25/12+0.30*sin(t*4/12))
        let wagYaw = tail.step((0.83-0.35*racing)*wag-0.36*turn,4.15,0.58,dt)
        var blink: Float = 0
        for at: Float in [0.71,3.38,5.04,7.85,10.70,10.99] {
            let x = time-at
            blink = max(blink,ease(-0.066,0.001,x)*ease(0.119,0.024,x))
        }

        var p = DogPose()
        p.time = time
        p.heading = heading
        p.torso = V3(0.085*load,0.936+0.061*travel+0.043*racing+lift+0.018*breath-0.089*braking,
                     (0.038-0.023*gait)*sway*travel+0.052*turn)
        p.spinePitch = -0.142*load+(walkRock+sprint)*travel+0.013*breath
        p.stretch = 1+0.037*racing*sin(phaseAngle-0.17)
        p.breath = 0.024*breath
        let neck = basis(yaw:0,pitch:p.spinePitch,roll:0)*V3(0.754*p.stretch,0.665,0)
        let nodBob = 0.036*travel*sin(2*phaseAngle+0.28)
        p.head = p.torso + neck + V3(0.249*cos(headYaw),nodBob-0.089*racing,0.254*sin(headYaw))
        p.headYaw = headYaw
        p.headPitch = nod+0.034*travel*sin(2*phaseAngle-0.28)+0.018*breath
        p.headRoll = headRoll
        p.earLeft=V2(clamp(lEar,-0.41,0.86),0.09*sin(t*7/12)+0.08*turn+0.12*flick)
        p.earRight=V2(clamp(rEar,-0.41,0.86),0.055*cos(t*7/12)-0.13*turn)
        p.blink = blink
        p.smile = clamp(0.80+0.17*travel+0.105*sin(t*23/12)-0.235*braking,0.33,1)
        p.gaze = V2(focus,clamp(bearing*1.54,-1,1))
        p.tailYaw = clamp(wagYaw,-1.01,1.01)
        p.tailPitch = 0.635+0.11*sin(t*25/12+0.92)-0.17*racing+0.083*breath+0.085*load
        p.pendantSwing = clamp(lag+0.41*sway*travel,-1,1)
        for i in 0..<4 {
            let v = rotate(feet[i].position-position,by:-heading)
            p.paws[i]=V3(v.x,feet[i].height,v.y)
            p.pawAngles[i]=angularDelta(feet[i].angle-heading)
            p.toePitch[i]=feet[i].pitch
        }
        pose=p
    }
}
