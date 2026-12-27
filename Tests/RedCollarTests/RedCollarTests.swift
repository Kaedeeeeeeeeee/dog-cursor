import Foundation
import simd
import XCTest
import WheatKit
@testable import RedCollarKit

final class RedCollarTests: XCTestCase {
    private func xyz(_ v: SIMD4<Float>) -> V3 { V3(v.x,v.y,v.z) }
    func testRetargetedContactsAndTailLinks() {
        let tape = Demonstration()
        var prev = tape.samples.last!.actor
        var maxLock: Float = 0, minPaw: Float = .infinity, maxLink: Float = 0
        for item in tape.samples {
            let motor = item.actor
            let pose = Companion(motor)
            let palette = pose.skin()
            XCTAssertEqual(palette.count,Bone.count)
            for i in 0..<4 {
                let next = motor.feet[i]
                if prev.feet[i].planted && next.planted {
                    maxLock = max(maxLock,length(prev.feet[i].position-next.position)*Companion.stride)
                }
                let p = pose.paws[i]
                let world = motor.position*Companion.stride + rotate2(V2(p.x,p.z),motor.heading)
                XCTAssertLessThan(length(world-next.position*Companion.stride),0.000005)
                minPaw = min(minPaw,p.y)
                let rest = Companion.bindChains[i]
                let j = pose.joints(i)
                for k in 0..<3 {
                    let end = palette[Bone.limb(i)+k]*F4(rest[k+1],1)
                    XCTAssertLessThan(length(xyz(end)-j[k+1]),0.0001)
                }
                if next.planted {
                    let bound = palette[Bone.limb(i)+3]*F4(rest[4],1)
                    XCTAssertLessThan(length(xyz(bound)-p),0.0001)
                }
            }
            var last = V3.zero
            for i in 0...Bone.tailLinks {
                let r = Companion.tailLength/Float(Bone.tailLinks)
                let rest = Companion.tailBase - V3(Float(i)*r,0,0)
                let p = xyz(palette[Bone.tail+i]*F4(rest,1))
                if i>0 { maxLink = max(maxLink,abs(length(p-last)-r)) }
                XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.z.isFinite)
                last = p
            }
            prev = motor
        }
        print("Motor ticks",tape.samples.count,"locked drift",maxLock,"lowest contact",minPaw,"tail length error",maxLink)
        XCTAssertEqual(maxLock,0)
        XCTAssertEqual(minPaw,0)
        XCTAssertLessThan(maxLink,0.00001)
        XCTAssertEqual(Set(tape.samples.map { $0.actor.action }),Set(Action.allCases))
    }

    func testShowAndLoop() {
        let show = Showcase()
        for small in [false,true] {
            let ticks = (small ? Demonstration.seconds : Showcase.seconds)*Motion.hz
            let size = small ? V2(384,128) : V2(1920,1080)
            var prior = show.frame(at:-1/120,size:size,small:small)
            let first = show.frame(at:0,size:size,small:small)
            XCTAssertLessThan(length(first.actor.head-prior.actor.head),0.01)
            XCTAssertLessThan(abs(first.actor.roll-prior.actor.roll),0.015)
            var peak: Float = 0, largestStep: Float = 0, blinks = 0
            for i in 0..<ticks {
                let shot = show.frame(at:Double(i)/120,size:size,small:small)
                peak = max(peak,abs(shot.actor.roll))
                if shot.actor.blink>0.80 { blinks+=1 }
                if let cursor = shot.cursor {
                    XCTAssertTrue((0.018...0.96).contains(cursor.x),"pointer X \(cursor) at \(i)")
                    XCTAssertTrue((0.004...0.937).contains(cursor.y),"pointer Y \(cursor) at \(i)")
                }
                let d = shot.actor.heading-prior.actor.heading
                largestStep = max(largestStep,abs(atan2(sin(d),cos(d))))
                if small {
                    XCTAssertEqual(shot.scale*size.y,Showcase.compactPoints,accuracy:0.00001)
                }
                prior = shot
            }
            print("Show",small ? "compact":"full","ticks",ticks,"peak tilt",peak,"largest turn",largestStep,"closed ticks",blinks)
            XCTAssertGreaterThan(peak,0.13)
            XCTAssertGreaterThan(blinks,4)
            XCTAssertLessThan(largestStep,0.057)
        }
    }

    func testWindowEdgesLeapAndSettling() {
        for compact in [false,true] {
            let session = PortraitSession()
            session.small(compact)
            session.follow()
            var leaps = 0
            var speed: Float = 0
            for point in [V2(1014,58),V2(21,573),V2(630,319),V2(78,406)] {
                session.point(point)
                var stop = 0
                for i in 0..<500 {
                    session.advance(seconds:1/60)
                    let a = session.motion
                    let view = session.frame()
                    let px = view.anchor * session.size
                    let k = view.scale*session.size.y
                    XCTAssertGreaterThan(px.x,k*3.22)
                    XCTAssertLessThan(px.x,session.size.x-k*3.22)
                    if a.airborne {
                        leaps+=1
                        XCTAssertTrue(a.feet.allSatisfy { !$0.planted && $0.height>0 })
                    }
                    speed = max(speed,a.speed)
                    if a.speed<0.018 && abs(a.turnRate)<0.013 && i>36 && a.feet.allSatisfy(\.planted) {
                        stop=i; break
                    }
                }
                if stop==0 {
                    let m = session.motion
                    print("settling",compact,point,m.position,m.heading,m.speed,m.turnRate,m.feet.map { $0.planted })
                }
                XCTAssertGreaterThan(stop,0,"never settled at \(point)")
            }
            print("Window",compact ? "small":"normal","leap updates",leaps,"peak speed",speed)
            if compact { XCTAssertGreaterThan(leaps,20) }
            else { XCTAssertEqual(leaps,0) }
            XCTAssertGreaterThan(speed,3.61)
        }
    }

    func testCloseupLooksAndTilts() {
        let session = PortraitSession()
        session.inspect()
        session.point(V2(970,189))
        session.react()
        for _ in 0..<18 { session.advance(seconds:1/60) }
        let shot = session.frame()
        XCTAssertLessThan(shot.actor.glance.x,-0.57)
        XCTAssertGreaterThan(shot.actor.glance.y,0.237)
        XCTAssertLessThan(shot.actor.roll,0)
        session.orbit(V2(310,1000))
        session.zoom(2)
        XCTAssertEqual(session.inspectionZoom,1.47,accuracy:0.001)
        XCTAssertGreaterThan(abs(session.inspectionAngle),2)
        XCTAssertLessThan(session.frame().elevation,0.7)
        session.leave()
        for _ in 0..<53 { session.advance(seconds:1/60) }
        XCTAssertLessThan(length(session.frame().actor.glance),0.0001)
        session.inspect()
        XCTAssertEqual(session.inspectionAngle,0)
        XCTAssertEqual(session.inspectionZoom,1)
    }

    func testGlanceLeadsHeadOnReversal() {
        for view in InspectionPose.allCases {
            let subject = PortraitSession()
            let neutral = PortraitSession()
            subject.inspect(view)
            neutral.inspect(view)
            subject.point(V2(980,310))
            for _ in 0..<36 {
                subject.advance(seconds:1/60)
                neutral.advance(seconds:1/60)
            }
            XCTAssertLessThan(subject.frame().actor.yaw-neutral.frame().actor.yaw,-0.13)
            subject.point(V2(54,310))
            for _ in 0..<5 {
                subject.advance(seconds:1/60)
                neutral.advance(seconds:1/60)
            }
            let early = subject.frame().actor
            XCTAssertGreaterThan(early.glance.x,0.23)
            XCTAssertLessThan(early.yaw-neutral.frame().actor.yaw,-0.056)
            for _ in 0..<27 {
                subject.advance(seconds:1/60)
                neutral.advance(seconds:1/60)
            }
            XCTAssertGreaterThan(subject.frame().actor.yaw-neutral.frame().actor.yaw,0.128)
        }
    }

    func testSeatedAndRestingPoseInteraction() {
        let session = PortraitSession()
        for pose in [InspectionPose.seated, .resting] {
            session.inspect(pose)
            let start = session.frame()
            XCTAssertEqual(start.actor.sitting,pose == .seated)
            XCTAssertEqual(start.actor.reclining,pose == .resting)
            session.point(V2(962,181))
            session.react()
            for _ in 0..<18 { session.advance(seconds:1/60) }
            let looked = session.frame()
            XCTAssertLessThan(looked.actor.glance.x,-0.67)
            XCTAssertGreaterThan(looked.actor.glance.y,0.331)
            let intendedSide: Float = pose == .seated ? -1 : 1
            XCTAssertGreaterThan((looked.actor.roll-start.actor.roll)*intendedSide,0.113)
            XCTAssertNotEqual(start.actor.ears,looked.actor.ears)
            session.leave()
            for n in 0..<1440 {
                session.advance(seconds:1/120)
                if n.isMultiple(of:6) { session.orbit(V2(4.2,0)) }
                let f = session.frame()
                XCTAssertEqual(f.actor.paws,start.actor.paws)
                XCTAssertLessThanOrEqual(abs(session.inspectionAngle),.pi)
                let palette = f.actor.skin()
                for m in palette {
                    XCTAssertTrue((m[0]+m[1]+m[2]+m[3]).sum().isFinite)
                }
                if n.isMultiple(of:60) {
                    for i in 0..<4 {
                        let paw = palette[Bone.limb(i)+3]*F4(Companion.homes[i],1)
                        XCTAssertLessThan(length(xyz(paw)-start.actor.paws[i]),0.0001)
                    }
                }
            }
            session.pause()
            let frozen = session.frame()
            session.advance(seconds:0.04)
            XCTAssertEqual(session.frame().actor.head,frozen.actor.head)
            session.step(-1)
            XCTAssertNotEqual(session.frame().actor.heading,frozen.actor.heading)
            session.zoom(3)
            XCTAssertEqual(session.inspectionZoom,2.14,accuracy:0.00001)
            session.small(true)
            XCTAssertEqual(session.mode,.follow)
            XCTAssertTrue(session.compact)
            XCTAssertFalse(session.frame().actor.sitting || session.frame().actor.reclining)
        }
    }

    func testClockModesAndFrameStepping() {
        let model = PortraitSession()
        for _ in 0..<Showcase.seconds*60 { model.advance(seconds:1/60) }
        XCTAssertEqual(model.tick,0)
        model.step(-1)
        XCTAssertEqual(model.tick,Showcase.seconds*120-2)
        model.step(1)
        XCTAssertEqual(model.tick,0)
        model.advance(seconds:0.08)
        XCTAssertEqual(model.tick,0)
        model.small(true)
        model.step(-1)
        XCTAssertEqual(model.tick,Demonstration.seconds*120-2)
        model.small(false)
        XCTAssertEqual(model.tick,Showcase.seconds*120-2)
    }

    func testModelGeometryAndMaterials() {
        let dog = Sculpt()
        XCTAssertEqual(dog.triangles.count%3,0)
        XCTAssertGreaterThan(dog.vertices.count,80_000)
        XCTAssertGreaterThan(dog.strands.count,500_000)
        XCTAssertLessThan(Int(dog.triangles.max()!),dog.vertices.count)
        let ids = Set(dog.vertices.map{ Int($0.uv.w) })
        for id in Material.coat.rawValue...Material.eyelid.rawValue { XCTAssertTrue(ids.contains(id)) }
        XCTAssertTrue(dog.vertices.allSatisfy { v in
            v.p.sum().isFinite && v.n.sum().isFinite && v.color.sum().isFinite && v.uv.sum().isFinite &&
                v.p.w>=0 && v.n.w>=0 && v.n.w<Float(Bone.count) && (0...1).contains(v.color.w)
        })
        XCTAssertTrue(dog.strands.allSatisfy { s in
            s.p.sum().isFinite && s.n.sum().isFinite && s.end.sum().isFinite && s.bend.sum().isFinite &&
                s.end.w>0 && s.p.w>=0 && s.n.w<Float(Bone.count)
        })
        print("Mesh",dog.triangles.count/3,"triangles",dog.strands.count,"strands",Bone.count,"transforms")
    }
}
