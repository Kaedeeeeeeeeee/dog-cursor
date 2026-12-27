import Foundation
import simd
import WheatKit

/// AppKit screen points, including negative origins. Pixel scaling belongs
/// exclusively to the two drawing surfaces.
public enum DesktopSize: Int, CaseIterable {
    case small, medium, large

    public var pointsPerUnit: CGFloat {
        switch self {
        case .small: return 10
        case .medium: return 14
        case .large: return 19
        }
    }

    public var canvasSide: CGFloat { ceil(pointsPerUnit * 3.4) * 2 }
}

public struct DesktopChase {
    public enum Phase: String {
        case watching, noticing, turning, pursuing, leaping, recovering, yielding, resting
    }

    public let size: DesktopSize
    public var bounds: CGRect { pursuit.bounds }
    public var center: CGPoint { pursuit.center }
    /// Screen points per second, positive y up. Neither value is ball-relative.
    public var velocity: V2 { pursuit.velocity }
    public var phase: Phase { sit > 0.55 && pursuit.phase == .watching ? .resting : pursuit.phase }
    public private(set) var pointer: CGPoint
    public var dragging: Bool { dragged || externalHold }
    public private(set) var lastInput: TimeInterval
    public private(set) var lastPounce: TimeInterval = -.infinity
    public var pressed: Bool { pressOrigin != nil || externalHold }

    private var pursuit: DesktopPursuit
    private var pressOrigin: CGPoint?
    private var dragged = false
    private var externalHold = false
    private var lastStep: TimeInterval
    private var stoppedAt: TimeInterval?
    private var lastTravel: TimeInterval = -.infinity
    private var tick = 0
    private var motor: Motion
    private var stride: DoudouStride
    private var crouch: Float = 0
    private var sit: Float = 0
    private var eyes = V2.zero
    private var neck = V2.zero
    private var bowAt: TimeInterval = -.infinity
    private var release: (pose: Companion, start: TimeInterval)?
    private static let elevation: Float = 0.23

    public init(pointer: CGPoint, bounds: CGRect, size: DesktopSize, at time: TimeInterval) {
        self.pointer = pointer
        self.size = size
        lastInput = time
        lastStep = time
        pursuit = DesktopPursuit(pointer: pointer, bounds: bounds, size: size, at: time)
        let look = screenDelta(pursuit.center, pointer)
        motor = Motion(heading: atan2(-look.y, look.x))
        stride = DoudouStride(motor)
        stoppedAt = time
    }

    /// Nil while walking, reacting, bowing or using the mouse. A stationary
    /// interaction can sample this clock without taking control of the ball.
    public func stationaryDuration(at time: TimeInterval) -> TimeInterval? {
        guard let since = stoppedAt, time >= since, !pressed, opacity >= 0.99,
              time - lastPounce >= 0.68, pursuit.phase == .watching else { return nil }
        return time - since
    }

    public mutating func setWorkArea(_ next: CGRect, occupied: CGRect?) {
        let previous = center
        pursuit.setWorkArea(next, occupied: occupied)
        if previous != center { stride = DoudouStride(motor) }
    }

    /// A marker interruption gives the dog back to this motor at the last
    /// presented root. Do not tween back to the old seat or move the marker.
    public mutating func resume(from visit: DesktopBallPlay.Output, at time: TimeInterval) {
        pursuit.resume(at: visit.center)
        let pose = visit.frame.actor
        motor = Motion(heading: pose.heading)
        stride = DoudouStride(motor)
        neck = V2(pose.yaw, pose.pitch)
        eyes = pose.glance * 0.6
        sit = 0
        stoppedAt = nil
        lastStep = time
        lastInput = time
        release = (pose, time)
    }

    /// The exact marker never waits for a simulation step, even when a click
    /// occurs entirely between display frames.
    public mutating func observe(_ point: CGPoint, leftDown: Bool, at time: TimeInterval,
                                 activity: Bool = false, yieldingToDrag: Bool = false) {
        guard activity || point != pointer || leftDown != (pressOrigin != nil) ||
                externalHold != yieldingToDrag else { return }
        if time - bowAt < 0.67 && (leftDown || yieldingToDrag || length(screenDelta(pointer, point)) > 6) {
            release = (frame(at: time).actor, time)
            bowAt = -.infinity
        }
        pursuit.moved(from: pointer, to: point, held: pressed || leftDown || yieldingToDrag, at: time)
        externalHold = yieldingToDrag
        pointer = point
        lastInput = time
        stoppedAt = nil
        if let origin = pressOrigin {
            if externalHold || hypot(point.x - origin.x, point.y - origin.y) >= 4 { dragged = true }
            if !leftDown {
                if !dragging {
                    lastPounce = time
                    if length(velocity) < 95 && length(screenDelta(center, point)) < 8 * Float(size.pointsPerUnit) + 45 {
                        bowAt = time
                    }
                }
                pressOrigin = nil
                dragged = false
            }
        } else if leftDown {
            pressOrigin = point
            dragged = externalHold
        }
    }

    /// If the real hotspot crosses the dog, clear the control immediately.
    /// During selection the entire text line gets priority.
    public var opacity: CGFloat {
        let k = size.pointsPerUnit
        let clearX = abs(center.x - pointer.x) - 2.85 * k
        let clearY = abs(center.y - pointer.y) - 2.15 * k
        let distance = dragging ? clearY : max(clearX, clearY)
        return CGFloat(smooth(5, 14, Float(distance))) * (dragging ? 0.58 : 1)
    }

    public func markerOpacity(at time: TimeInterval) -> Float {
        if dragging { return 0.32 }
        if pressed { return 0.67 }
        return time - lastInput > 0.9 ? 0.55 : 0.96
    }

    public func framesPerSecond(at time: TimeInterval, reducedMotion: Bool, lowPower: Bool) -> Int {
        let idle = time - lastInput
        let active = reducedMotion || lowPower ? 30 : 60
        // A far ball can stop before the dog arrives. Don't freeze a runner
        // halfway across a wide display, or replay an abandoned Space.
        if time - lastStep < 0.25 {
            if length(velocity) > 1 || phase == .turning { return active }
            // Long runs need time for the final steps, weight transfer and
            // seated pose, even if the pointer has been quiet for seconds.
            if idle >= 1.5 && !reducedMotion && time - lastTravel < 3.65 { return 15 }
        }
        if idle >= 4.5 { return 0 }
        if idle >= 1.5 { return 15 }
        return active
    }

    public mutating func advance(to time: TimeInterval, reducedMotion: Bool = false) {
        let dt = 1.0 / Double(Motion.hz)
        // Never replay time spent asleep or in a suspended Space.
        lastStep = max(lastStep, time - 0.10)
        while lastStep + dt <= time + 1e-8 {
            lastStep += dt
            step(at: lastStep, reducedMotion: reducedMotion)
        }
    }

    private mutating func step(at time: TimeInterval, reducedMotion: Bool) {
        let dt = Motion.dt
        if let release, time - release.start >= 0.19 { self.release = nil }
        let previous = center
        var heading = pursuit.step(at: time, pointer: pointer, heading: motor.heading,
                                   pressed: pressed, dragging: dragging, reduced: reducedMotion)
        // For a ball directly behind, finish the turn on the side the
        // eyes picked, even if the last braking step crossed the ±π seam.
        if abs(shortest(heading - motor.heading)) > 2.91 && abs(eyes.x) > 0.4 {
            heading = motor.heading + copysign(2.89, eyes.x)
        }
        let speed = length(velocity)
        if speed > 1 || pursuit.phase == .turning { lastTravel = time }
        let pace = min(reducedMotion ? 2.8 : 8.65, speed / (Float(size.pointsPerUnit) * Companion.stride))
        let target = forward2(heading) * (Motion.homeRadius + max(pace / 6.4, pace * pace / 38))
        tick = (tick + 1) % (Motion.hz * 12)
        let listen = smooth(0.24, 0.96, Float(time - lastInput)) * smooth(48, 3, speed)
        motor.step(toward: target, time: Float(tick) * dt, interest: listen)
        // Actual clamped displacement per tick. The desktop stride solver
        // accounts for the projection and rebases its own contacts.
        stride.update(motor, listen: listen, screenDelta: screenDelta(previous, center),
                      pointsPerUnit: size.pointsPerUnit, elevation: Self.elevation,
                      paceLimit: reducedMotion ? 2.8 : 8.65)
        motor.translate(-motor.position)

        // A saccade takes the shortest route to the live target. The neck
        // follows later, including during the short pre-turn surprise.
        let d = screenDelta(center, pointer)
        let k = Float(size.pointsPerUnit)
        let age = Float(time - pursuit.noticeBegan)
        var pan = shortest(atan2(-d.y, d.x) - motor.heading)
        if abs(pan) > 2.91 && abs(eyes.x) > 0.25 { pan = copysign(abs(pan), eyes.x) }
        let elevation = atan2(d.y - k * 0.71, max(2.7 * k, abs(d.x)))
        let gaze = V2(limit(pan * 0.86, -1.02, 1.02), limit(elevation * 0.64, -0.54, 0.50))
        if age >= 0 { eyes += (gaze - eyes) * (1 - exp(-46 * dt)) }
        if age >= 0.034 { neck += (gaze - neck) * (1 - exp(-13.2 * dt)) }

        let waiting = pursuit.phase == .watching && !pressed && speed < 2 &&
            abs(motor.turnRate) < 0.42 && time - lastPounce >= 0.68 && time >= lastInput
        if waiting {
            if stoppedAt == nil { stoppedAt = time }
        } else { stoppedAt = nil }
        let idle = Float(stationaryDuration(at: time) ?? 0)
        let rest: Float = reducedMotion ? 0 : smooth(2.1, 3.0, idle)
        sit += (rest - sit) * (1 - exp(-(rest > sit ? 8 : 21) * dt))
        let load: Float = pressed && !dragging && speed < 55 ? 1 : 0
        crouch += (load - crouch) * (1 - exp(-16 * dt))
    }

    private func bound(_ actor: inout Companion, at time: TimeInterval) {
        let t = pursuit.leapProgress
        let lift = 4 * t * (1 - t)
        let land = Float(time - pursuit.landed)
        let weight = smooth(0, 0.06, land) * smooth(0.21, 0.07, land)
        guard lift > 0 || weight > 0 else { return }
        let arc = 0.14 * sin(t * tau)
        actor.body.y += 0.39 * lift - 0.12 * weight
        actor.head.y += 0.39 * lift + arc - 0.16 * weight
        actor.spine += arc - 0.11 * weight
        actor.pitch += 0.62 * arc
        actor.lengthScale += 0.026 * lift
        actor.actionLegs?.crouch = weight * 0.7
        for i in 0..<4 {
            let front = i < 2
            actor.paws[i].y += (front ? 0.54 : 0.48) * lift
            actor.paws[i].x += (front ? 0.22 : -0.17) * lift
            actor.toes[i] += (front ? -0.37 : -0.56) * lift
            actor.actionLegs?.load[i] *= 1 - lift
        }
    }

    public func frame(at time: TimeInterval, reducedMotion: Bool = false) -> PortraitFrame {
        var actor = stride.actor
        if sit > 0.001 {
            var seat = Companion.seated()
            seat.heading = actor.heading
            seat.blink = actor.blink
            seat.wag = actor.wag
            seat.roll = actor.roll
            actor.sit(towards: seat, amount: sit)
        }
        let lag = eyes - neck
        actor.yaw = limit(actor.yaw * 0.18 + neck.x * 0.86, -0.95, 0.95)
        actor.pitch = limit(actor.pitch * 0.48 + neck.y * 0.84, -0.62, 0.64)
        actor.glance = V2(limit(1.27 * eyes.x + lag.x * 0.84, -1, 1),
                          limit(1.57 * eyes.y + lag.y * 0.96, -1, 1))
        actor.head.z = lerp(actor.head.z, 0.29 * sin(actor.yaw), 0.84)
        actor.head.y += 0.106 * neck.y
        actor.ears[0].x += 0.14 * lag.y - 0.16 * lag.x
        actor.ears[1].x += 0.16 * lag.y + 0.16 * lag.x
        actor.body.y -= 0.13 * crouch
        actor.head.y -= 0.29 * crouch
        actor.spine -= 0.11 * crouch
        actor.actionLegs?.crouch = crouch
        if let release {
            let weight = smooth(0.19, 0, Float(time - release.start))
            let old = release.pose
            actor.body = lerp(actor.body, old.body, weight)
            actor.spine = lerp(actor.spine, old.spine, weight)
            actor.pitch = lerp(actor.pitch, old.pitch, weight)
            actor.yaw = lerp(actor.yaw, old.yaw, weight)
            actor.roll = lerp(actor.roll, old.roll, weight)
            actor.head = lerp(actor.head, old.head, weight)
            for i in 0..<4 {
                actor.paws[i] = lerp(actor.paws[i], old.paws[i], weight)
                actor.toes[i] = lerp(actor.toes[i], old.toes[i], weight)
                actor.pawTurns[i] = lerp(actor.pawTurns[i], old.pawTurns[i], weight)
            }
        }
        if !reducedMotion {
            bound(&actor, at: time)
            let t = Float(time - bowAt) * 1.8
            if t >= 0, t < 1.20 {
                let contact = raised(forward2(actor.heading) * Approach.reach, TennisBall.radius)
                Fetch.playBow(&actor, at: t, root: .zero, contact: contact, dropping: false)
            }
        }
        var frame = PortraitFrame()
        frame.actor = actor
        frame.focus = V3(0, 1.55, 0)
        frame.elevation = Self.elevation
        frame.scale = Float(size.pointsPerUnit / size.canvasSide)
        frame.focalLength = 4096
        frame.compact = true
        frame.desktop = true
        return frame
    }
}
