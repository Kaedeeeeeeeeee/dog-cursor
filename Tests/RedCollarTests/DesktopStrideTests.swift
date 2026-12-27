import XCTest
import simd
import WheatKit
@testable import RedCollarKit

final class DesktopStrideTests: XCTestCase {
    private struct Trace {
        var beats = [Int]()
        var contacts = [Int: Int]()
        var stepLengths = [Float]()
        var lastLanding = [V2?](repeating: nil, count: 4)
        var previousMask = 15
        var sway: Float = 0
        var height: Float = 0
        var suspension: Float = 0
        var meanStep: Float { stepLengths.reduce(0,+)/Float(max(1,stepLengths.count)) }

        mutating func record(_ legs: DoudouStride, _ root: V2) {
            let a = legs.actor
            var mask = 0
            for i in 0..<4 where legs.contacts[i] {
                mask |= 1<<i
                if previousMask & (1<<i) == 0 {
                    let position = root + rotate2(plane(a.paws[i]),a.heading)
                    if let old = lastLanding[i] { stepLengths.append(distance(position,old)) }
                    lastLanding[i] = position
                    beats.append(i)
                }
            }
            if mask == 0 { suspension = max(suspension,a.paws.map { $0.y }.min()!) }
            previousMask = mask
            contacts[mask,default:0] += 1
            sway = max(sway,abs(a.body.z))
            height = max(height,a.paws[0].y)
        }
    }

    private func straight(_ pace: Float) -> Trace {
        var m = Motion(heading:0)
        var legs = DoudouStride(m)
        var trace = Trace()
        for tick in 0..<1200 {
            let target = Motion.homeRadius + max(pace/6.4,pace*pace/38)
            m.step(toward:m.position+V2(target,0),time:Float(tick)*Motion.dt)
            legs.update(m)
            if tick >= 240 { trace.record(legs,m.position*Companion.stride) }
        }
        print("speed",pace,"stride",trace.meanStep,"lift",trace.height,"sway",trace.sway,"suspension",trace.suspension,
              "contacts",trace.contacts,"beats",trace.beats.prefix(16))
        return trace
    }

    func testProbingWalkFourBeatsDiagonalsAndFlight() {
        let slow = straight(0.32)
        let walk = straight(1.35)
        let trot = straight(3.3)
        let run = straight(7.8)
        XCTAssertGreaterThan(slow.beats.count,15)
        XCTAssertGreaterThan(slow.contacts[15,default:0],100)
        XCTAssertLessThan(slow.meanStep,walk.meanStep*0.68)
        XCTAssertLessThan(slow.height,walk.height)
        XCTAssertGreaterThan(slow.sway,0.045)
        XCTAssertGreaterThan(slow.sway,walk.sway)
        XCTAssertGreaterThan(walk.beats.count,38)
        // Right hind, right fore, left hind, left fore (cyclic).
        for trace in [slow,walk] {
            for (a,b) in zip(trace.beats,trace.beats.dropFirst()) {
                XCTAssertEqual([3,2,0,1][a],b)
            }
            XCTAssertEqual(trace.contacts[0,default:0],0)
        }
        for mask in [6,9] { XCTAssertGreaterThan(trot.contacts[mask,default:0],350) }
        for mask in [0,3,12] { XCTAssertGreaterThan(run.contacts[mask,default:0],65) }
        XCTAssertGreaterThan(run.suspension,0.10)
        XCTAssertGreaterThan(run.height,trot.height)
        XCTAssertGreaterThan(run.meanStep,trot.meanStep)
    }

    /// Reconstruct the rendered toe and heel from the final skin. Use a
    /// stationary motor deliberately, so an accidental treadmill cannot pass.
    func testSkinLockWithExternalTravelTurnsRebasingAndStop() {
        var motor = Motion(heading:0)
        var legs = DoudouStride(motor)
        var heading: Float = 0
        var root = V2.zero
        var old = [V3?](repeating:nil,count:8)
        var slip: Float = 0, peak: Float = 0, lean: Float = 0
        var samples = 0, steps = 0
        var previous = legs.actor
        for tick in 0..<2400 {
            let t = Float(tick)*Motion.dt
            let speed = 8.4*smooth(0,5,t)*smooth(6.35,6,t) + 2.0*smooth(7,8,t)*smooth(15,14,t)
            let turn = 2.4*smooth(7,8,t)*smooth(13,12,t) - 3.8*smooth(15,16,t)*smooth(17,16,t)
            heading = shortest(heading+turn*Motion.dt)
            let delta = forward2(heading)*(speed*Motion.dt*Companion.stride)
            root += delta
            motor.step(toward:.zero,time:t)
            legs.update(motor,displacement:delta,heading:heading)
            let actor = legs.actor
            let skin = actor.skin(model:.tennis)
            let contacts = legs.contacts
            if t>6 && t<6.55 { lean = max(lean,-actor.spine) }
            for i in 0..<4 {
                peak = max(peak,distance(previous.paws[i],actor.paws[i]))
                if previous.paws[i].y>0 && contacts[i] { steps += 1 }
                for end in 0..<2 {
                    let key = i*2+end
                    guard contacts[i] else { old[key] = nil; continue }
                    let bind = Companion.homes[i]+V3(end==0 ? -0.12 : 0.18,0,0)
                    let p = skin[Bone.limb(i)+3]*F4(bind,1)
                    let point = raised(root+rotate2(V2(p.x,p.z),actor.heading),p.y)
                    if let last = old[key] {
                        samples += 1
                        slip = max(slip,distance(last,point))
                    }
                    old[key] = point
                }
            }
            previous = actor
        }
        print("toe and heel lock",slip,"pairs",samples,"landings",steps,"peak pad delta",peak,"brake",lean)
        XCTAssertGreaterThan(samples,8000)
        XCTAssertGreaterThan(steps,100)
        XCTAssertLessThan(slip,0.00002)
        XCTAssertLessThan(peak,0.18)
        XCTAssertGreaterThan(lean,0.09)
        XCTAssertTrue(legs.contacts.allSatisfy{$0})
        for i in 0..<4 { XCTAssertLessThan(distance(legs.actor.paws[i],Companion.homes[i]),0.01) }
    }

    func testNoTreadmillAndMirroredWeightTransfer() {
        var motor = Motion(heading:0)
        var parked = DoudouStride(motor)
        var left = parked, right = parked
        var angle: Float = 0
        var inward: Float = 0, counter: Float = 0, difference: Float = 0
        for tick in 0..<360 {
            let time = Float(tick)*Motion.dt
            motor.step(toward:motor.position+V2(9,0),time:time)
            parked.update(motor,displacement:.zero,heading:0)
            XCTAssertEqual(parked.contacts,[true,true,true,true])
            XCTAssertEqual(parked.actor.paws,Companion.homes)
            let turn = smooth(0.1,0.45,time)*smooth(1.9,1.3,time)
            angle += turn*3.1*Motion.dt
            let path = forward2(angle)*(1.2*Motion.dt)
            left.update(motor,displacement:path,heading:angle)
            right.update(motor,displacement:V2(path.x,-path.y),heading:-angle)
            inward = max(inward,left.actor.body.z-right.actor.body.z)
            counter = max(counter,right.actor.wagLag-left.actor.wagLag)
            difference = max(difference,left.actor.ears[0].x-right.actor.ears[0].x)
        }
        XCTAssertGreaterThan(inward,0.06)
        XCTAssertGreaterThan(counter,0.16)
        XCTAssertGreaterThan(difference,0.05)
    }

    func testProjectedContactAtAllSizesIncludingFastScreenTransfers() {
        let elevation: Float = 0.23
        for size in DesktopSize.allCases {
            let scale = Float(size.pointsPerUnit)
            var motor = Motion(heading:0)
            var stride = DoudouStride(motor)
            var center = V2.zero
            var previous = [V2?](repeating:nil,count:4)
            var slip: Float = 0, peak: Float = 0
            var counts = [Int](repeating:0,count:5)
            var landings = [Int](repeating:0,count:5)
            var last = stride.actor
            for tick in 0..<1800 {
                let segment = tick/360
                let u = Float(tick%360)*Motion.dt
                let speed: Float = [9,42,170,920,0][segment] * smooth(0,0.45,u)*smooth(2.8,2.15,u)
                let heading: Float = [0,0.56,.pi/2,.pi,0][segment]
                let pace = min(8.65,speed/(scale*Companion.stride))
                let target = Motion.homeRadius + max(pace/6.4,pace*pace/38)
                motor.step(toward:forward2(heading)*target,time:Float(tick)*Motion.dt)
                let delta = forward2(-heading)*(speed*Motion.dt)
                center += delta
                stride.update(motor,screenDelta:delta,pointsPerUnit:size.pointsPerUnit,elevation:elevation)
                motor.translate(-motor.position)
                let a = stride.actor
                let contacts = stride.contacts
                let skin = a.skin(model:.tennis)
                for i in 0..<4 {
                    peak = max(peak,distance(a.paws[i],last.paws[i]))
                    XCTAssertEqual(contacts[i],a.paws[i].y == 0)
                    guard contacts[i] else { previous[i] = nil; continue }
                    let toe = skin[Bone.limb(i)+3]*F4(Companion.homes[i]+V3(0.18,0,0),1)
                    let world = rotate2(V2(toe.x,toe.z),a.heading)
                    let point = center + V2(world.x,toe.y*cos(elevation)-world.y*sin(elevation))*scale
                    if let old = previous[i] {
                        if speed>0 { counts[segment] += 1 }
                        slip = max(slip,distance(old,point))
                    } else if speed>0 {
                        landings[segment] += 1
                    }
                    previous[i] = point
                }
                last = a
            }
            print("desktop",size,"projected drift pt",slip,"peak",peak,"locked pairs",counts,"landings",landings)
            XCTAssertLessThan(slip,0.0005)
            XCTAssertLessThan(peak,0.25)
            XCTAssertGreaterThan(counts[0],600)
            XCTAssertGreaterThan(counts[1],150)
            XCTAssertGreaterThan(landings[2],12)
            XCTAssertGreaterThan(landings[3],12)
            XCTAssertTrue(stride.contacts.allSatisfy{$0})
        }
    }
}
