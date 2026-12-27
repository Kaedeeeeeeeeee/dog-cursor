import XCTest
import simd
import WheatKit
@testable import RedCollarKit

final class StrideTests: XCTestCase {
    private struct Probe {
        var least = V3(repeating:.infinity), most = V3.zero
        var previous: Companion?
        var planted = [Bool](repeating:false,count:4)
        var world = [V2](repeating:.zero,count:4)
        var lock: Float = 0, delta: Float = 0, step: Float = 0, gap: Float = 10
        var badJoint = 0, samples = 0
        var jointStep:Float = 0
        var leastTime=0, worst=0, worstKnee=0
        var elbow:Float=0, carpus:Float=0, knee:Float=0, hock:Float=0
        var minimumToe:Float=10
        mutating func append(_ p: Companion, root: V2, contacts: [Bool], at tick: Int) {
            for i in 0..<4 {
                let j = p.joints(i)
                let a = j[1]-j[0], b=j[2]-j[1], c=j[3]-j[2]
                let lengths = V3(length(a),length(b),length(c))
                if i<2 { least=simd_min(least,lengths); most=simd_max(most,lengths) }
                func angle(_ u:V3,_ v:V3)->Float {
                    atan2(u.x*v.y-u.y*v.x,u.x*v.x+u.y*v.y)*180/Float.pi
                }
                let bend = angle(a,b), fold = angle(b,c)
                if !lengths.sum().isFinite || (i<2 ? bend < -0.001 : bend > 0.001) { badJoint+=1 }
                if i<2 { elbow=max(elbow,bend); carpus=max(carpus,abs(fold)) }
                else { knee=max(knee,-bend); hock=max(hock,fold) }
                let point = root + rotate2(plane(p.paws[i]),p.heading)
                if planted[i] && contacts[i] {
                    lock=max(lock,distance(world[i],point))
                    samples += 1
                }
                planted[i]=contacts[i]
                world[i]=point
                let sole=p.paws[i].y+0.114+0.187*sin(p.toes[i])-0.111*cos(p.toes[i])
                minimumToe=min(minimumToe,sole)
                if let old=previous {
                    let d = distance(p.paws[i],old.paws[i])
                    if d>step {step=d; worst=tick}
                    let k=old.joints(i)
                    let dd=max(distance(j[1],k[1]),distance(j[2],k[2]))
                    if dd>jointStep {jointStep=dd; worstKnee=tick}
                    delta=max(delta,abs(shortest(p.heading-old.heading)))
                }
                for n in 0..<i {
                    let d=distance(p.paws[i],p.paws[n])
                    if d<gap {gap=d; leastTime=tick}
                }
            }
            previous=p
        }
        func dump(_ name:String) {
            print(name,"front limb range",least,most,"elbow/wrist/stifle/hock",elbow,carpus,knee,hock,
                  "minToe",minimumToe,"worst world-lock",lock,"over",samples,"samples","badJoint",badJoint,
                  "max delta",delta,"max pad/step",step,"at",worst,"max joint/step",jointStep,"at",worstKnee,
                  "min gap",gap,"at",leastTime)
        }
    }

    func testSideCameraAndFold() {
        let comparison = StrideComparison()
        var old = Probe(), new = Probe()
        let total = Int(120*StrideComparison.duration)
        for tick in 0..<total {
            let s = Double(tick)/120
            let v2 = comparison.frame(at:s,revised:false)
            let v3 = comparison.frame(at:s,revised:true)
            XCTAssertEqual(v2.ground,v3.ground)
            XCTAssertEqual(v2.scale,v3.scale)
            XCTAssertEqual(v2.elevation,v3.elevation)
            XCTAssertEqual(v2.anchor,v3.anchor)
            XCTAssertEqual(v2.focus,v3.focus)
            XCTAssertEqual(v2.focalLength,v3.focalLength)
            XCTAssertEqual(v2.actor.heading,v3.actor.heading)
            old.append(v2.actor,root:v2.ground!,contacts:v2.actor.paws.map{$0.y==0},at:tick)
            new.append(v3.actor,root:v3.ground!,contacts:v3.actor.paws.map{$0.y==0},at:tick)
        }
        old.dump("side v2")
        new.dump("side v3")
        XCTAssertGreaterThan(new.carpus,66)
        XCTAssertGreaterThan(new.carpus,old.carpus+45)
        XCTAssertGreaterThan(new.elbow,75)
        XCTAssertGreaterThan(new.knee,68)
        XCTAssertGreaterThan(new.hock,77)
        XCTAssertLessThan(new.step,old.step)
        XCTAssertLessThan(new.jointStep,old.jointStep)
        XCTAssertLessThan(new.most.y-new.least.y,0.039)
        XCTAssertLessThan(new.lock,0.00002)
        XCTAssertGreaterThan(new.samples,780)
        XCTAssertGreaterThan(new.minimumToe,-0.001)
        XCTAssertEqual(new.badJoint,0)
    }

    func testLeadsAndSuspension() {
        // The diagonal trot should resolve into staggered hind and fore pairs.
        // A missed lift used to leave one pair trotting well into a sprint.
        let course = StrideComparison()
        var pairs = [Int:Int]()
        var lead = [Int]()
        var prior = 0
        for tick in 0..<Int(120*StrideComparison.duration) {
            let p = course.frame(at:Double(tick)/120,revised:true).actor
            var mask=0
            for leg in p.paws.indices where p.paws[leg].y == 0 {mask |= 1 << leg}
            if tick>=242 && tick<=308 && [6,9].contains(mask) { pairs[mask,default:0]+=1 }
            if tick>=376 && tick<=441 {
                if [0,3,12].contains(mask) { pairs[mask,default:0]+=1 }
                for i in 0..<4 where mask & (1<<i) != 0 && prior & (1<<i) == 0 {lead.append(i)}
            }
            prior=mask
        }
        for mask in [6,9,3,12] {XCTAssertGreaterThan(pairs[mask,default:0],4)}
        XCTAssertGreaterThan(pairs[0,default:0],0)
        XCTAssertTrue(lead.count>=6)
        for pair in zip(lead,lead.dropFirst()) {XCTAssertEqual((pair.0+1)%4,pair.1)}
    }

    func testRunningTurnAndEmergencyStop() {
        let tape=Demonstration()
        var steps=DoudouStride(tape.samples[0].actor)
        var probe=Probe()
        var turns=0, brakes=0
        for (tick,s) in tape.samples.enumerated() {
            steps.update(s.actor)
            if s.actor.action == .turning { turns += 1 }
            if s.actor.action == .braking { brakes += 1 }
            probe.append(steps.actor,root:s.actor.position*Companion.stride,contacts:steps.contacts,at:tick)
        }
        probe.dump("course v3")
        XCTAssertGreaterThan(turns,3)
        XCTAssertGreaterThan(brakes,10)
        XCTAssertLessThan(probe.lock,0.00002)
        XCTAssertLessThan(probe.delta,0.055)
        XCTAssertLessThan(probe.step,0.179)
        XCTAssertLessThan(probe.jointStep,0.19)
        XCTAssertGreaterThan(probe.gap,0.212)
        XCTAssertGreaterThan(probe.minimumToe,-0.001)
        XCTAssertEqual(probe.badJoint,0)
        XCTAssertTrue(steps.contacts.allSatisfy{$0})
    }

    func testRapidReversals() {
        var m=Motion(heading:0)
        var steps=DoudouStride(m)
        var probe=Probe()
        let points=[V2(9,0),V2(-9,0),V2(6,2),V2(-6,-2),V2(0,7),V2(0,-7),V2(-10,-3)]
        for tick in 0..<3600 {
            let dest = tick < 3200 ? points[(tick/89)%points.count] : m.position
            m.step(toward:dest,time:Float(tick)*Motion.dt)
            steps.update(m)
            probe.append(steps.actor,root:m.position*Companion.stride,contacts:steps.contacts,at:tick)
        }
        probe.dump("turn v3")
        XCTAssertLessThan(probe.lock,0.00002)
        XCTAssertLessThan(probe.step,0.18)
        XCTAssertLessThan(probe.jointStep,0.19)
        XCTAssertGreaterThan(probe.gap,0.212)
        XCTAssertGreaterThan(probe.minimumToe,-0.001)
        XCTAssertEqual(probe.badJoint,0)
        XCTAssertTrue(steps.contacts.allSatisfy{$0})
    }
}
