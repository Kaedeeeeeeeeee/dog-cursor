import Foundation
import simd
import WheatKit

/// A presentation override for a stationary desktop pointer. No AppKit, event
/// sources, steering or cursor ownership. The host keeps advancing its own pose.
public struct DesktopBallPlay {
    public enum Phase: String { case watching, approaching, sniffing, pickingUp, playing, puttingDown, backingAway }

    /// Replaces the green cursor rim in the SAME layer. Never render a second
    /// sphere in the dog drawable (which can be a frame behind or skipped).
    public struct Toy: Equatable {
        public let center: CGPoint
        public let radius: CGFloat
        public let grip: CGFloat
        public let spin: CGFloat
        public let lipAngle: CGFloat
    }

    public struct Output {
        public let phase: Phase
        public let center: CGPoint
        public let frame: PortraitFrame
        public let toy: Toy?
    }

    private var seed: UInt64
    private var lastTime: TimeInterval?
    private var origin: CGPoint?
    private var since: TimeInterval = 0
    private var decided = false
    private var cooldown: TimeInterval = -.infinity
    private var visit: Visit?

    public init(seed: UInt64 = .random(in: 0 ... .max)) { self.seed = seed }

    /// Keep rendering past the host's normal idle cutoff only during this visit.
    public var active: Bool { visit != nil }

    /// Call for each real input, including a click or round trip between draws.
    /// Stop, display changes and Space changes also use this entry point.
    public mutating func interrupt(at time: TimeInterval) {
        since = time
        lastTime = time
        origin = nil
        decided = false
        visit = nil
    }

    private mutating func random() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(seed >> 40) / 16777216
    }

    /// AppKit points, monotonic seconds. The caller can veto the whole visit
    /// (buttons, accessibility, power, other gestures or a native ball cursor).
    public mutating func sample(at time: TimeInterval, pointer: CGPoint, home: CGPoint,
                                bounds: CGRect, size: DesktopSize, base: PortraitFrame,
                                allowed: Bool, stationaryFor: TimeInterval? = nil) -> Output? {
        if !allowed || pointer != origin || lastTime.map({ time < $0 || time - $0 > 0.35 }) == true {
            interrupt(at: time)
            origin = pointer
            return nil
        }
        lastTime = time
        let age = Float(min(time - since, stationaryFor ?? .infinity))
        if age < 1.65 {
            guard age > 0.24 else { return nil }
            var pose = base
            let look = smooth(0.24, 0.76, age) * smooth(1.62, 1.09, age)
            pose.actor.roll += (pointer.x > home.x ? 0.13 : -0.13) * look
            pose.actor.ears[0].x += 0.12 * look
            pose.actor.ears[1].y -= 0.09 * look
            return Output(phase: .watching, center: home, frame: pose, toy: nil)
        }
        if !decided {
            decided = true
            guard time >= cooldown, age < 2.1,
                  !base.actor.sitting, base.desktop, base.ball == nil, base.cursor == nil,
                  let path = Path(pointer: pointer, home: home, bounds: bounds, size: size,
                                  frame: base) else { return nil }
            // The first eligible rest introduces the toy. Subsequent long
            // pauses can be ignored entirely or end after just a sniff.
            let choice: Float = cooldown.isFinite ? random() : 1
            guard choice >= 0.26 else { return nil }
            visit = Visit(path: path, start: time, curiosity: random(), vigor: random(),
                          sniffOnly: choice < 0.48, standing: base.actor)
            cooldown = time + Double(30 + 31 * random())
        }
        guard visit != nil else { return nil }
        guard visit?.path.size == size, visit?.path.bounds == bounds else {
            interrupt(at: time)
            return nil
        }
        let result = visit?.draw(at: time, base: base)
        if result == nil { self.visit = nil }
        return result
    }
}

private extension DesktopBallPlay {
    struct Path {
        let pointer, home, stop, control: CGPoint
        let bounds: CGRect
        let size: DesktopSize
        let heading: Float
        let contact: V3
        let distance: Float

        init?(pointer: CGPoint, home: CGPoint, bounds: CGRect, size: DesktopSize, frame: PortraitFrame) {
            let k = size.pointsPerUnit
            let room = bounds.insetBy(dx: 3.05*k + 2, dy: 2.34*k + 2)
            guard bounds.insetBy(dx: 13, dy: 13).contains(pointer), room.contains(home) else { return nil }
            // Approach from either side, including after a vertical run.
            // Both the muzzle and the forepaws must have space to land.
            let right: Float = 0.32, left: Float = .pi - 0.32
            let options = pointer.x > home.x ? [right, left] : [left, right]
            var choice: (Float, V3, CGPoint)?
            for heading in options {
                let contact = raised(forward2(heading) * Approach.reach, 0.32)
                let d = Self.offset(contact, frame, k)
                let stop = CGPoint(x: pointer.x - d.x, y: pointer.y - d.y)
                guard room.contains(stop) else { continue }
                choice = (heading, contact, stop)
                break
            }
            guard let (heading, contact, stop) = choice else { return nil }
            let distance = Float(hypot(stop.x - home.x, stop.y - home.y) / k)
            guard distance < 14 else { return nil }
            // A curved approach keeps the body on the outside of the ball
            // when arriving from below. Its convex hull stays in the safe area.
            let side: CGFloat = heading == right ? -1 : 1
            let across = max(3.75 * k, side * (home.x - pointer.x) * 0.74)
            let x = pointer.x + side * across
            let y = stop.y + (home.y - stop.y) * 0.22 + 0.48 * k
            self.control = CGPoint(x: min(room.maxX, max(room.minX, x)),
                                   y: min(room.maxY, max(room.minY, y)))
            self.pointer = pointer
            self.home = home
            self.bounds = bounds
            self.size = size
            self.heading = heading
            self.contact = contact
            self.stop = stop
            self.distance = distance
        }

        // Portrait.metal's parallel camera, in screen points with +Y up.
        static func offset(_ p: V3, _ frame: PortraitFrame, _ k: CGFloat) -> CGPoint {
            CGPoint(x: CGFloat(p.x) * k,
                    y: CGFloat((p.y - frame.focus.y) * cos(frame.elevation) - p.z * sin(frame.elevation)) * k)
        }

        func position(_ progress: Float) -> CGPoint {
            let s = CGFloat(progress), r = 1 - s
            return CGPoint(x: r*r*home.x + 2*r*s*control.x + s*s*stop.x,
                           y: r*r*home.y + 2*r*s*control.y + s*s*stop.y)
        }
    }

    struct Visit {
        let path: Path
        let start: TimeInterval
        let curiosity, vigor: Float
        let sniffOnly: Bool
        let standing: Companion

        private let stance: Motion
        private var gait: DoudouStride
        private var tick = 0

        init(path: Path, start: TimeInterval, curiosity: Float, vigor: Float, sniffOnly: Bool, standing: Companion) {
            self.path = path
            self.start = start
            self.curiosity = curiosity
            self.vigor = vigor
            self.sniffOnly = sniffOnly
            self.standing = standing
            stance = Motion(heading: standing.heading)
            gait = DoudouStride(stance)
        }

        mutating func draw(at time: TimeInterval, base: PortraitFrame) -> Output? {
            let seconds = time - start
            let wait = 0.15 + 0.42 * curiosity
            let travel = limit(path.distance / (3.17 + 0.72 * vigor), 1.05, 2.45)
            let arrive = wait + travel
            let bite = arrive + 1.10 + 0.48 * curiosity
            let drop = bite + 2.08 + 0.91 * vigor
            let depart = sniffOnly ? bite : drop + 0.63
            let end = depart + travel * 0.91
            guard seconds < Double(end) + 0.64 else { return nil }

            func progress(_ t: Float) -> Float {
                smooth(wait, arrive, t) - smooth(depart, end, t)
            }
            // Use the same contact solver as the chase. Step the actual
            // Bézier displacement at 120 Hz, also when walking backwards.
            let lead = screenDelta(path.home, path.control)
            let startFacing = standing.heading + shortest(atan2(-lead.y, lead.x) - standing.heading)
            let turn = shortest(path.heading - startFacing)
            while Double(tick + 1) / Double(Motion.hz) <= seconds + 1e-8 {
                let old = path.position(progress(Float(tick) * Motion.dt))
                tick += 1
                let u = Float(tick) * Motion.dt
                let f = progress(u)
                let orient = smooth(0, wait + 0.24, u) * smooth(end, end - 0.53, u)
                let heading = lerp(standing.heading, startFacing, orient) + turn * smooth(0.25, 0.93, f)
                let delta = screenDelta(old, path.position(f))
                gait.update(stance, screenDelta: delta, pointsPerUnit: path.size.pointsPerUnit,
                            elevation: base.elevation, heading: heading)
            }
            let t = Float(tick) * Motion.dt
            let center = path.position(progress(t))
            let phase: Phase
            if t < wait { phase = .watching }
            else if t < arrive { phase = .approaching }
            else if t >= depart { phase = .backingAway }
            else if sniffOnly || t < bite - 0.36 { phase = .sniffing }
            else if t < bite + 0.52 { phase = .pickingUp }
            else if t < drop - 0.62 { phase = .playing }
            else { phase = .puttingDown }

            var a = standing
            let step = gait.actor
            a.heading = step.heading
            a.paws = step.paws
            a.toes = step.toes
            a.pawTurns = step.pawTurns
            a.actionLegs = step.actionLegs
            let load = smooth(0, 0.25, t) * smooth(end, end - 0.30, t)
            let shift = (step.body - Companion.trunk) * load
            a.body += shift
            a.head += shift * 0.78
            a.spine += step.spine * load
            a.bend += step.bend * load
            a.yaw *= 1 - smooth(0, 0.62, t)
            a.roll *= 1 - smooth(0, 0.62, t)
            a.pitch = lerp(a.pitch, -0.18, smooth(0, 0.65, t))
            a.glance *= 1 - smooth(0, 0.82, t)
            a.blink = max(a.blink * smooth(0.12, 0, t), Showcase.eyelids(t, [wait + 0.22, bite, drop + 0.17]))
            let breathing = 0.025 * sin(4.2 * t)
            a.body.y += breathing
            a.head.y += breathing
            let beat = 10.4 * t + sin(3.1 * t)
            let interest = smooth(0, 0.57, t) * smooth(end, depart, t)
            a.wag += 0.36 * interest * sin(beat)
            a.wagLag += 0.29 * interest * sin(beat - 0.91)

            let sniff = smooth(arrive - 0.37, arrive + 0.24, t) * smooth(bite + 0.32, bite - 0.30, t)
            let nose = sin((t - arrive) * 15.9)
            let lower = sniffOnly ? 0 : max(smooth(bite - 0.38, bite, t) * smooth(bite + 0.55, bite + 0.09, t),
                                            smooth(drop - 0.57, drop - 0.05, t) * smooth(drop + 0.62, drop + 0.12, t))
            let grip: Float = sniffOnly ? 0 : smooth(bite - 0.31, bite, t) * smooth(drop + 0.28, drop, t)
            let play = smooth(bite + 0.15, bite + 0.62, t) * smooth(drop - 0.46, drop - 0.98, t) * grip
            let toss = (t - bite) * (10.3 + 2.3 * vigor)
            let shake = sin(toss + 0.44 * sin(toss * 0.53)) * play
                * (0.68 + 0.32 * cos(toss * 0.46))
            let dip = lerp((0.70 + 0.055 * nose) * sniff, 1, lower)
            a.jaw = grip
            a.smile = lerp(a.smile, 0.085, grip)
            a.roll += shake * 0.27
            a.yaw += 0.26 * shake + 0.12 * sniff * sin(9.4 * t) * (1 - lower)
            a.pitch = lerp(a.pitch + play * (0.28 + 0.12 * sin(7.2 * t)), -0.68, dip)
            a.head.y += play * 0.13 * sin(7.2 * t)
            a.ears[0].x += 0.24 * shake - 0.12 * dip
            a.ears[1].x -= 0.20 * shake + 0.12 * dip
            a.swing += 0.39 * play * sin(toss - 0.74)
            a.body += V3(0.16, -0.245, 0) * dip
            a.spine -= 0.34 * dip
            a.bow = dip
            a.actionLegs?.crouch = dip
            // Solve the head around the *rig's* grip, after all rotations.
            let local = raised(rotate2(plane(path.contact), -a.heading), path.contact.y)
            a.head = lerp(a.head, local - (a.mouth - a.head), dip)
            for i in 0..<2 {
                let reach = smooth(arrive - 0.26 + 0.11 * Float(i), arrive + 0.13 + 0.11 * Float(i), t)
                    * smooth(depart + 0.25, depart - 0.12, t)
                a.paws[i].x += 0.34 * reach
                a.paws[i].y += 0.56 * reach * (1 - reach)
            }
            var pose = base
            if t > end {
                a.heading = base.actor.heading + shortest(a.heading - base.actor.heading)
                a.sit(towards: base.actor, amount: smooth(end, end + 0.64, t))
            }
            pose.actor = a
            let toy = grip > 0 ? token(a, pose, center, grip, shake, t >= bite && t <= drop) : nil
            return Output(phase: phase, center: center, frame: pose, toy: toy)
        }

        func token(_ actor: Companion, _ frame: PortraitFrame, _ center: CGPoint,
                   _ grip: Float, _ shake: Float, _ attached: Bool) -> Toy {
            let k = path.size.pointsPerUnit
            let mouth = actor.mouthPosition(at: .zero)
            let p = Path.offset(mouth, frame, k)
            let skull = Path.offset(raised(rotate2(plane(actor.head), actor.heading), actor.head.y), frame, k)
            let position = CGPoint(x: center.x + p.x, y: center.y + p.y)
            let radius = max(3.35, k * 0.295)
            return Toy(center: attached ? position : path.pointer,
                       radius: 10 + (radius - 10) * CGFloat(grip),
                       grip: CGFloat(grip), spin: CGFloat(actor.roll + shake * 0.25),
                       lipAngle: atan2(skull.y - p.y, skull.x - p.x))
        }
    }
}
