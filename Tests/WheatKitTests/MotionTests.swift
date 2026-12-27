import XCTest
@testable import WheatKit
import simd

final class MotionTests: XCTestCase {
    func testAllDemoSamplesIncludingLoopSeam() {
        let tape=Demonstration()
        let states=Set(tape.samples.map { $0.actor.action })
        XCTAssertEqual(states,Set(Action.allCases))
        XCTAssertEqual(tape.samples.count,1440)
        var prev=tape.samples.last!.actor
        var maxContact:Float=0
        var smallestY:Float=1, largestY:Float=0
        var maxPawReach:Float=0
        for sample in tape.samples {
            let a=sample.actor
            let frame=sample.shot(aspect:16/9)
            let target=frame.target!
            XCTAssertTrue((0.04...1.70).contains(target.x))
            smallestY=min(smallestY,target.y)
            largestY=max(largestY,target.y)
            XCTAssertLessThan(abs(angularDelta(a.heading-prev.heading)),0.053)
            for i in 0..<4 {
                let foot=a.feet[i]
                let before=prev.feet[i]
                if foot.planted && before.planted {
                    maxContact=max(maxContact,length(foot.position-before.position))
                    XCTAssertEqual(foot.height,0)
                    XCTAssertEqual(foot.pitch,0)
                }
                let r=a.pose.paws[i]
                let global=a.position+rotate(V2(r.x,r.z),by:a.heading)
                XCTAssertLessThan(length(global-foot.position),0.00001)
                maxPawReach=max(maxPawReach,length(V2(r.x,r.z)-Motion.sockets[i]))
                XCTAssertGreaterThanOrEqual(foot.height,0)
            }
            prev=a
        }
        print("Demo drift",maxContact,"reach",maxPawReach,"marker Y",smallestY,largestY)
        XCTAssertEqual(maxContact,0)
        XCTAssertLessThan(maxPawReach,0.77)
        XCTAssertLessThan(largestY,0.94)
        XCTAssertGreaterThan(smallestY,0.012)
        XCTAssertLessThan(length(tape.samples.first!.actor.pose.head-tape.samples.last!.actor.pose.head),0.01)
    }
    func testFixedTickAndReversal() {
        var dog=Motion()
        var maxYaw:Float=0
        for i in 0..<1600 {
            let next = i<180 ? V2(15,0) : (i<620 ? V2(-12,1.1) : V2(1,0))
            let prev=dog
            dog.step(toward:next,time:Float(i%1440)/120)
            maxYaw=max(maxYaw,abs(dog.turnRate))
            XCTAssertTrue(dog.heading.isFinite)
            for j in 0..<4 where dog.feet[j].planted && prev.feet[j].planted {
                XCTAssertEqual(dog.feet[j].position,prev.feet[j].position)
            }
        }
        XCTAssertLessThanOrEqual(maxYaw,5.84)
        XCTAssertEqual(dog.speed,0)
        XCTAssertTrue(dog.feet.allSatisfy(\.planted))
        XCTAssertLessThanOrEqual(length(V2(1,0)-dog.position),Motion.homeRadius+0.015)
    }

    func testLiveCornersAndIdle() {
        for compact in [false,true] {
            let studio=Studio()
            studio.compact=compact
            studio.follow()
            let points=[V2(951,52),V2(7,545),V2(612,245),V2(370,407)]
            for goal in points {
                studio.point(goal)
                var elapsed=0
                for update in 0..<1200 {
                    studio.advance(seconds:1/60)
                    let shot=studio.current()
                    let xy=shot.dog*studio.size.y
                    XCTAssertGreaterThan(xy.x,shot.scale*studio.size.y*2.01)
                    XCTAssertGreaterThan(xy.y,shot.scale*studio.size.y*2.96)
                    XCTAssertLessThan(xy.x,studio.size.x-shot.scale*studio.size.y*2.01)
                    XCTAssertLessThan(xy.y,studio.size.y-60)
                    if studio.live.speed<0.001 && abs(studio.live.turnRate)<0.015 && update>30 {
                        elapsed=update;break
                    }
                }
                print("Size",compact ? "48pt" : "large","goal",goal,"settled",Float(elapsed)/60,"s")
                XCTAssertGreaterThan(elapsed,0)
            }
        }
    }


    func testSmallPounceAndPlanting() throws {
        let studio = Studio()
        studio.compact=true
        studio.follow()
        studio.point(V2(903,310))
        var airborneTicks=0
        var high:Float=0
        var sample:Shot?
        for _ in 0..<290 {
            let before=studio.live
            studio.advance(seconds:1/180)
            let actor=studio.live
            if actor.airborne {
                airborneTicks+=1
                XCTAssertTrue(actor.feet.allSatisfy { !$0.planted && $0.height>0 })
                if actor.pose.torso.y>high {
                    high=actor.pose.torso.y
                    sample=studio.current()
                }
            }
            for i in 0..<4 where before.feet[i].planted && actor.feet[i].planted {
                XCTAssertEqual(before.feet[i].position,actor.feet[i].position)
            }
        }
        XCTAssertGreaterThan(airborneTicks,30)
        XCTAssertGreaterThan(high,1.72)
        XCTAssertFalse(studio.live.airborne)
        XCTAssertGreaterThan(studio.current().dog.x*studio.size.y,841)
        if let path=ProcessInfo.processInfo.environment["WHEAT_QA"], var shot=sample {
            let metal=try Painter()
            // Same rig at the apex. Centre the inspection camera on the flight.
            shot.dog=V2(0.90,0.899)
            shot.scale=0.176
            let data=try metal.render(shot,width:790,height:438,quality:2)
            try Painter.savePNG(data,width:790,height:438,to:URL(fileURLWithPath:path+"/Wheat-bound.png"))
        }
    }

    func testDemoClockAndFrameSeeking() {
        let a=Studio(),b=Studio()
        for _ in 0..<360 { a.advance(seconds:1/30) }
        for _ in 0..<720 { b.advance(seconds:1/60) }
        XCTAssertEqual(a.current().pose.time,0)
        XCTAssertEqual(b.current().pose.time,0)
        a.stepFrame(-1)
        XCTAssertEqual(a.current().pose.time,12-1/60,accuracy:0.00001)
        a.stepFrame(1)
        XCTAssertEqual(a.current().pose.time,0)
        XCTAssertEqual(a.current().pose.head,b.current().pose.head)
    }

    func testRapidReversalsRemainFinite() {
        var dog=Motion()
        var highestReach:Float=0
        for i in 0..<14400 {
            let t=Float(i)/120
            let next=V2(6.15*sin(t*3.7),5.55*sin(t*2.1+1.2))
            let prev=dog
            dog.step(toward:next,time:Float(i%1440)/120)
            for j in 0..<4 {
                let paw=dog.pose.paws[j]
                highestReach=max(highestReach,length(V2(paw.x,paw.z)-Motion.sockets[j]))
                if dog.feet[j].planted && prev.feet[j].planted {
                    XCTAssertEqual(dog.feet[j].position, prev.feet[j].position)
                }
            }
            XCTAssertTrue(dog.heading.isFinite && dog.pose.head.x.isFinite && dog.pose.head.y.isFinite)
        }
        XCTAssertLessThan(highestReach,0.95)
        print("Rapid-reversal maximum reach",highestReach)
    }
}
