import Foundation
import simd
import WheatKit

// The dog lives in AppKit points (+y up). The motor uses +z towards the
// camera, so the sign change happens only when reading/writing a bearing.
func screenDelta(_ from: CGPoint, _ to: CGPoint) -> V2 {
    V2(Float(to.x - from.x), Float(to.y - from.y))
}

private extension CGRect {
    func inside(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, minX), maxX), y: min(max(p.y, minY), maxY))
    }

    func dogArea(_ k: CGFloat) -> CGRect {
        insetBy(dx: min(width / 2, 3.1 * k + 2), dy: min(height / 2, 2.45 * k + 2))
    }
}

/// This is a steering policy, not a position relative to the cursor. There
/// is no leash. Only a physical screen edge may clip an integrated step.
struct DesktopPursuit {
    private(set) var center: CGPoint
    private(set) var velocity = V2.zero
    private(set) var phase: DesktopChase.Phase = .watching
    private(set) var bounds: CGRect
    private(set) var noticeBegan: TimeInterval = -.infinity
    private(set) var landed: TimeInterval = -.infinity
    private(set) var leapProgress: Float = 0
    private let k: Float
    private let body: V2
    private var limits: CGRect
    private var entry: CGPoint?
    private var motionAt: TimeInterval
    private var burstAt: TimeInterval
    private var burstOrigin: CGPoint
    private var lastJump: TimeInterval = -.infinity
    private var reactUntil: TimeInterval = -.infinity
    private var observeUntil: TimeInterval = -.infinity
    private var nextLook: TimeInterval
    private var ballVelocity = V2.zero
    private var onTextLine = false
    private var closing = false
    private var run = 0
    private var stoppingGap: Float = 28
    private var givingWay: V2?
    private var takeoff: TimeInterval?
    private var flightDuration: TimeInterval = 0
    private var missed = false

    init(pointer p: CGPoint, bounds: CGRect, size: DesktopSize, at t: TimeInterval) {
        let unit = size.pointsPerUnit
        k = Float(unit)
        body = V2(2.85, 2.15) * k
        self.bounds = bounds
        limits = bounds.dogArea(unit)
        // Only the first appearance needs a placement. Prefer open room
        // towards the interior and never use this as a future destination.
        let x = p.x < bounds.midX ? 1.0 : -1.0
        let y = p.y < bounds.midY ? 1.0 : -1.0
        center = limits.inside(CGPoint(x: p.x + x * (3.7 * unit + 11),
                                       y: p.y + y * (2.8 * unit + 19)))
        motionAt = t
        burstOrigin = p
        burstAt = t
        nextLook = t + 2.2
    }

    /// Preserve the runner when the ball changes displays. Aim through the
    /// shared span first, then let the ball steer again. A disconnected
    /// display (no occupied area) is the only immediate relocation.
    mutating func setWorkArea(_ next: CGRect, occupied: CGRect?) {
        bounds = next
        let safe = next.dogArea(CGFloat(k))
        guard let old = occupied, safe.inside(center) != center else {
            limits = safe
            entry = nil
            confine()
            return
        }
        // Aim a stride beyond the margin. If the ball immediately doubles
        // back while paws are still crossing, keep their current position
        // and their braking room on BOTH displays until fully inside.
        let inside = safe.insetBy(dx: min(8, safe.width / 4), dy: min(8, safe.height / 4))
        if old == next {
            limits = limits.union(safe)
            entry = inside.inside(center)
            return
        }
        limits = old.union(next).dogArea(CGFloat(k))
        let sharedX = (max(old.minX, next.minX) + min(old.maxX, next.maxX)) / 2
        let sharedY = (max(old.minY, next.minY) + min(old.maxY, next.maxY)) / 2
        var gate = safe.inside(center)
        if old.maxX <= next.minX || next.maxX <= old.minX {
            let half = max(0, (min(old.maxY, next.maxY) - max(old.minY, next.minY)) / 2 - 2.45 * CGFloat(k) - 2)
            gate.y = max(sharedY - half, min(sharedY + half, center.y))
        } else {
            let half = max(0, (min(old.maxX, next.maxX) - max(old.minX, next.minX)) / 2 - 3.1 * CGFloat(k) - 2)
            gate.x = max(sharedX - half, min(sharedX + half, center.x))
        }
        entry = inside.inside(gate)
    }

    // The last presented position, not the old waiting spot, is where
    // pursuit resumes if the user takes the toy out of the dog's mouth.
    mutating func resume(at position: CGPoint) {
        center = limits.inside(position)
        velocity = .zero
        ballVelocity = .zero
        closing = false
        givingWay = nil
        takeoff = nil
        leapProgress = 0
        landed = -.infinity
        observeUntil = -.infinity
        reactUntil = -.infinity
        phase = .watching
    }

    mutating func moved(from old: CGPoint, to point: CGPoint, held: Bool, at t: TimeInterval) {
        guard point != old else { return }
        let delta = screenDelta(old, point)
        let dt = Float(max(1.0 / 1000, t - motionAt))
        motionAt = t
        onTextLine = abs(delta.x) > 4 * abs(delta.y)
        let warp = max(135, 9.2 * k)
        if length(delta) >= warp || dt > 0.15 {
            ballVelocity = .zero
        } else {
            let sample = delta / dt
            let capped = sample * min(1, 950 / max(1, length(sample)))
            ballVelocity += (capped - ballVelocity) * (1 - exp(-22 * dt))
        }

        // Detect both a single warp and one split into high-rate samples.
        // No sample, however far away, may extend a running reaction.
        if t - burstAt > 0.085 { burstOrigin = old; burstAt = t }
        let jumped = length(screenDelta(burstOrigin, point)) >= warp || length(delta) >= warp
        guard jumped else { return }
        burstAt = t
        burstOrigin = point
        defer { lastJump = t }
        guard !held, t - lastJump > 0.30, t - noticeBegan > 0.86,
              length(screenDelta(center, point)) > warp * 0.82 else { return }
        noticeBegan = t
        reactUntil = t + (length(velocity) < 38 ? 0.158 : 0.112)
        observeUntil = -.infinity
        if takeoff == nil { phase = .noticing }
    }

    private mutating func confine() {
        let next = limits.inside(center)
        if center.x != next.x { velocity.x = 0 }
        if center.y != next.y { velocity.y = 0 }
        center = next
    }

    // Choose a viable exit once. Re-evaluating the sign under the pointer
    // every tick causes a trapped dog to oscillate along the menu bar.
    private func openDirection(_ delta: V2, vertical: Bool) -> V2 {
        let room = [Float(limits.maxX - center.x), Float(center.x - limits.minX),
                    Float(limits.maxY - center.y), Float(center.y - limits.minY)]
        let directions: [V2] = [V2(1, 0), V2(-1, 0), V2(0, 1), V2(0, -1)]
        var best = -Float.infinity
        var result = V2.zero
        for (i, direction) in directions.enumerated() where !vertical || i >= 2 {
            let margin: Float = vertical ? 29 + 1.15 * k : 29
            let need = (i < 2 ? body.x : body.y) + margin + dot(delta, direction)
            let shortfall = max(0, need - room[i])
            let score = shortfall > 0 ? -1_000 - shortfall : -need + min(10, room[i] / 20)
            if score > best { best = score; result = direction }
        }
        return result
    }

    /// Return the body's requested bearing. Eyes and neck always get the
    /// live ball vector, including while the body holds, brakes or overshoots.
    mutating func step(at t: TimeInterval, pointer: CGPoint, heading: Float,
                       pressed: Bool, dragging: Bool, reduced: Bool) -> Float {
        let dt = Motion.dt
        let speed = length(velocity)
        let forward = V2(cos(heading), -sin(heading))
        let live = screenDelta(center, pointer)
        let clearance = abs(live) - body
        let protected = max(clearance.x, clearance.y)
        let edge = bounds.inside(pointer)
        var delta = screenDelta(center, edge)
        var gap = length(max(abs(delta) - body, V2.zero))
        if let gate = entry {
            let safe = bounds.dogArea(CGFloat(k))
            let crossing = screenDelta(center, gate)
            if safe.inside(center) == center {
                entry = nil
                limits = safe
            } else {
                delta = crossing
                gap = length(delta) + 65
            }
        }

        if reduced || pressed {
            reactUntil = -.infinity
            observeUntil = -.infinity
        }
        if let start = takeoff {
            leapProgress = limit(Float((t - start) / flightDuration))
            if dot(velocity, live) < 0 { missed = true }
            if leapProgress >= 1 || reduced || dragging {
                takeoff = nil
                leapProgress = 0
                landed = t
            }
        }
        if dragging {
            givingWay = openDirection(live, vertical: true)
        } else if (protected < 16 || (givingWay != nil && protected <= 25)) && entry == nil {
            if givingWay == nil || speed < 0.01 {
                givingWay = openDirection(live, vertical: false)
            }
        } else if protected > 25 || entry != nil {
            givingWay = nil
        }

        if givingWay != nil {
            closing = false
        } else if gap > 44 + 1.5 * k || entry != nil {
            if !closing {
                run = (run + 1) % 5
                // End a run where braking leaves him. Vary the decision to
                // brake, never seek a chosen slot beside the marker.
                stoppingGap = [28, 36, 26, 42, 31][run] + 0.2 * k
                closing = true
            }
        } else if gap <= stoppingGap { closing = false }
        if t >= nextLook && closing && !pressed && !reduced && entry == nil &&
            gap < 148 && speed < 212 && t - motionAt < 0.11 && t - noticeBegan > 0.85 {
            // Sometimes the ball is worth watching for a moment. Commit
            // before the pause starts so a moving target cannot prolong it.
            observeUntil = t + 0.34
            nextLook = t + 3.65 + Double(run) * 0.27
        }

        var aim = forward
        var desired = V2.zero
        let acceleration = 840 + 37 * k
        let brake = 1380 + 45 * k
        let facing = delta / max(0.001, length(delta))
        if takeoff != nil {
            // Once airborne the landing point belongs to the take-off.
            phase = .leaping
            desired = velocity
        } else if let away = givingWay {
            phase = .yielding
            let needsRoom = dragging ? clearance.y < 27 + 1.15 * k : protected <= 25
            if needsRoom {
                desired = away * min(138, 8.3 * k)
                aim = away
            }
        } else if t < reactUntil {
            phase = .noticing
        } else if t - landed < (missed ? 0.105 : 0.045) {
            phase = .recovering
            if !missed { desired = velocity * 0.985 }
        } else if pressed || !closing || t < observeUntil {
            phase = .watching
            if !pressed && dot(facing, forward) < 0.53 && speed < 30 {
                aim = facing
                phase = .turning
            }
        } else {
            var path = delta
            if entry == nil {
                let lead = min(0.079, max(0, 0.55 * Float(t - noticeBegan))) * smooth(0.125, 0.016, Float(t - motionAt))
                path += ballVelocity * lead * smooth(42, 150, gap)
                // During a horizontal sweep, preserve the runner's own
                // side of the active line. Never force a left/right slot.
                if onTextLine && t - motionAt < 0.14 {
                    let spare = max(0, abs(delta.y) - body.y - 24)
                    path.y = copysign(min(spare, abs(path.y)), delta.y)
                }
            }
            aim = path / max(0.001, length(path))
            let aligned = dot(forward, aim)
            let room = max(0, gap - stoppingGap)
            // The last step scales with the dog. A fixed 26 pt/s floor
            // made the small dog trot right up to an abrupt stop. Give
            // each size room to plant a slower, exploratory forepaw.
            let approach = k * (0.41 + 1.34 * smooth(0, 1.72 * k, room))
            let cruise = min(920, approach + room * (1.53 + smooth(40, 260, room) * 1.30))
            let pace = min(cruise, sqrt(2 * brake * room))
            let drive = smooth(0.46, 0.94, aligned)
            desired = aim * ((reduced ? min(250, pace) : pace) * drive)
            phase = aligned < 0.72 ? .turning : .pursuing

            let launchSpeed = max(9.5 * k, min(423, 0.92 * gap))
            if !reduced && entry == nil && t - landed > 1.38 && gap > 147 &&
                speed > launchSpeed && aligned > 0.94 && dot(velocity / speed, aim) > 0.985 {
                let duration = 0.26 + 0.055 * abs(aim.y)
                let reach = speed * duration + speed * speed / (2 * brake)
                if reach + stoppingGap + 18 < gap && (gap > 245 || abs(aim.y) > 0.67) {
                    takeoff = t
                    flightDuration = Double(duration)
                    missed = false
                    phase = .leaping
                    desired = velocity
                    aim = forward
                }
            }
        }

        // Approach velocity, not position. A reversal first spends momentum
        // in the old direction, even if the ball has already crossed the dog.
        let change = desired - velocity
        let cap = dot(change, velocity) < 0 ? brake : acceleration
        velocity += change * min(1, (cap * dt) / max(0.001, length(change)))
        if length_squared(velocity) < 0.001 { velocity = .zero }
        center.x += CGFloat(velocity.x * dt)
        center.y += CGFloat(velocity.y * dt)
        confine()
        return length_squared(aim) < 0.1 ? heading : atan2(-aim.y, aim.x)
    }
}
