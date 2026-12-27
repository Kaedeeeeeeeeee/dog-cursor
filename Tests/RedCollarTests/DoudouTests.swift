import XCTest
import Foundation
import simd
import WheatKit
@testable import RedCollarKit

final class DoudouTests: XCTestCase {
    private func xyz(_ v: F4) -> V3 { V3(v.x,v.y,v.z) }

    func testHeadScaleWithoutRescalingWholeDog() {
        for name in ["front","side","three","full","sit","rest"] {
            let frame = PortraitFrame.study(name)
            let old = frame.actor.skin()
            let new = frame.actor.skin(model:.doudou)
            for i in [Bone.head,Bone.left,Bone.right] {
                let ratio = V3(length(xyz(new[i][0])),length(xyz(new[i][1])),length(xyz(new[i][2])))
                XCTAssertLessThan(distance(ratio,V3(0.862,0.864,0.838)),1e-5)
            }
            for i in [Bone.trunk,Bone.collar,Bone.strap]+Array(Bone.limb(0)..<Bone.count) {
                for j in 0..<4 { XCTAssertEqual(old[i][j],new[i][j]) }
            }
        }
        let original = Face(doudou:false)
        let revised = Face(doudou:true)
        XCTAssertLessThan(revised.vertex(1,0).x,original.vertex(1,0).x-0.05)
        XCTAssertLessThan(revised.orbit(1).center.z,original.orbit(1).center.z)
        let dog = Sculpt(model:.doudou)
        XCTAssertEqual(dog.triangles.count%3,0)
        XCTAssertLessThan(Int(dog.triangles.max()!),dog.vertices.count)
        XCTAssertGreaterThan(dog.strands.count,600_000)
        XCTAssertTrue(dog.vertices.allSatisfy {
            $0.p.sum().isFinite && $0.n.sum().isFinite && $0.uv.sum().isFinite && $0.color.sum().isFinite &&
            $0.p.w>=0 && $0.n.w<Float(Bone.count) && (0...1).contains($0.color.w)
        })
        XCTAssertTrue(dog.strands.allSatisfy {
            $0.p.sum().isFinite && $0.n.sum().isFinite && $0.end.sum().isFinite && $0.bend.sum().isFinite &&
            $0.end.w>0 && $0.p.w>=0 && $0.n.w<Float(Bone.count)
        })
        print("Doudou mesh",dog.triangles.count/3,"triangles",dog.strands.count,"hairs",Bone.count,"joints")
    }

    func testHandshakeContactsAndTiming() {
        let pose = Companion.greeting()
        let initial = pose.paws
        var previous = pose
        var peaks = V3.zero
        var error: Float = 0, maxStep: Float = 0, reach: Float = 0
        for tick in 0...360 {
            let current = PortraitFrame.greeting(at:Float(tick)*Motion.dt).actor
            let skin = current.skin(model:.doudou)
            XCTAssertTrue(current.sitting)
            for i in 1..<4 {
                XCTAssertEqual(current.paws[i],initial[i])
                let actual = skin[Bone.limb(i)+3]*F4(Companion.homes[i],1)
                error = max(error,distance(xyz(actual),initial[i]))
            }
            let chain = current.joints(0)
            for i in 0..<3 {
                let tip = xyz(skin[Bone.limb(0)+i]*F4(Companion.bindChains[0][i+1],1))
                error = max(error,distance(tip,chain[i+1]))
                peaks[i] = max(peaks[i],distance(chain[i],chain[i+1]))
            }
            reach = max(reach,current.paws[0].y)
            maxStep = max(maxStep,distance(current.paws[0],previous.paws[0]))
            if tick==19 {
                XCTAssertLessThan(current.glance.y,-0.60)
                XCTAssertGreaterThan(current.pitch,pose.pitch-0.04)
                XCTAssertEqual(current.paws,initial)
            }
            if tick==83 {
                XCTAssertLessThan(current.pitch,-0.15)
                XCTAssertGreaterThan(current.paws[0].y,0.61)
                XCTAssertLessThan(current.toes[0],-0.41)
            }
            if tick==193 {
                XCTAssertGreaterThan(current.paws[0].y,0.81)
                XCTAssertGreaterThan(current.smile,0.85)
                XCTAssertGreaterThan(current.roll,0.18)
                XCTAssertGreaterThan(current.pitch,pose.pitch)
            }
            previous = current
        }
        print("Doudou handshake right paw height",reach,"worst link/lock error",error,
              "maximum step",maxStep,"upper/lower/wrist lengths",peaks)
        XCTAssertLessThan(error,0.00001)
        XCTAssertEqual(previous.paws,initial)
        XCTAssertEqual(previous.head,pose.head)
        XCTAssertLessThan(maxStep,0.043)
        XCTAssertLessThan(peaks.max(),0.756)
    }

    func testShowSeamsTransitionsAndCompactClock() {
        let show = Showcase(model:.doudou)
        let legacy = Showcase()
        XCTAssertEqual(show.duration,19)
        XCTAssertEqual(show.intro,7)
        let wide = V2(1920,1080)
        let small = V2(384,128)
        var previous = show.frame(at:-Double(Motion.dt),size:wide)
        var yaw: Float = 0, jump: Float = 0, foot: Float = 0
        var lifted = 0
        for tick in 0..<(show.duration*Motion.hz) {
            let t = Double(tick)/Double(Motion.hz)
            let f = show.frame(at:t,size:wide)
            let actor = f.actor
            let delta = actor.heading-previous.actor.heading
            yaw = max(yaw,abs(atan2(sin(delta),cos(delta))))
            jump = max(jump,distance(actor.head,previous.actor.head))
            if actor.pawLift>0.89 { lifted += 1 }
            if t<7 {
                for i in 0..<4 { foot=max(foot,distance(actor.paws[i],previous.actor.paws[i])) }
                XCTAssertTrue(actor.paws.allSatisfy { $0.y >= -0.00001 })
                for m in actor.skin(model:.doudou) {
                    XCTAssertTrue((m[0]+m[1]+m[2]+m[3]).sum().isFinite)
                }
            }
            if t>=8 {
                let old = legacy.frame(at:t-4,size:wide)
                XCTAssertEqual(f.actor.paws,old.actor.paws)
                XCTAssertEqual(f.cursor,old.cursor)
            }
            if tick<Demonstration.seconds*Motion.hz {
                let compact = show.frame(at:t,size:small,small:true)
                let old = legacy.frame(at:t,size:small,small:true)
                XCTAssertEqual(compact.scale*small.y,Showcase.compactPoints,accuracy:0.0001)
                XCTAssertEqual(compact.cursor,old.cursor)
                XCTAssertEqual(compact.actor.paws,old.actor.paws)
                XCTAssertFalse(compact.actor.sitting)
            }
            previous=f
        }
        print("Doudou 120 Hz demo peak turn",yaw,"head step",jump,"seat paw step",foot,"lift ticks",lifted)
        XCTAssertGreaterThan(lifted,98)
        XCTAssertLessThan(yaw,0.057)
        XCTAssertLessThan(jump,0.068)
        XCTAssertLessThan(foot,0.069)
        let player = PortraitSession(model:.doudou)
        for _ in 0..<495 { player.advance(seconds:1.0/120) }
        XCTAssertTrue(player.frame().actor.sitting)
        XCTAssertEqual(player.label,"握手")
        player.small(true)
        XCTAssertEqual(player.tick,0)
        XCTAssertFalse(player.frame().actor.sitting)
        player.small(false)
        XCTAssertEqual(player.tick,show.intro*Motion.hz)
        player.replay()
        player.step(-1)
        XCTAssertEqual(player.tick,Motion.hz*show.duration-2)
        player.step(1)
        XCTAssertEqual(player.tick,0)
    }

    func testTinyCollarFromAllSides() throws {
        let artist = try Artist(model:.doudou)
        let show = Showcase(model:.doudou)
        var lowest = Int.max
        for moment in [0.0,1.8,3.7,5.2,6.7,8.25,9.9,11.2] {
            var frame = show.frame(at:moment,size:V2(384,128),small:true)
            // Do not let the red demonstration arrow count as a collar.
            frame.cursor = nil
            let pixels = try artist.render(frame,width:384,height:128,quality:0)
            var red = 0, dark = 0, light = 0
            for offset in stride(from:0,to:pixels.count,by:4) {
                let b = Int(pixels[offset]), g = Int(pixels[offset+1]), r = Int(pixels[offset+2])
                if r-max(g,b)>66 && r>87 { red += 1 }
                if max(b,g,r)<100 { dark += 1 }
                if g>124 && r-b>25 && r-g<41 { light += 1 }
            }
            lowest = min(red,lowest)
            XCTAssertGreaterThan(dark,72)
            XCTAssertGreaterThan(light,7)
            XCTAssertGreaterThanOrEqual(red,3)
        }
        print("Doudou compact minimum distinct collar pixels",lowest)
    }

    func testGreetingLoopJoins() {
        let first = PortraitFrame.greetingLoop(at:0)
        let last = PortraitFrame.greetingLoop(at:4)
        let prev = PortraitFrame.greetingLoop(at:4-1/120)
        XCTAssertEqual(first.actor.glance,last.actor.glance)
        XCTAssertEqual(first.actor.head,last.actor.head)
        XCTAssertEqual(first.actor.paws,last.actor.paws)
        XCTAssertLessThan(distance(first.actor.glance,prev.actor.glance),0.005)
        XCTAssertLessThan(abs(first.actor.roll-prev.actor.roll),0.004)
        let show = Showcase(model:.doudou)
        var reaches = 0
        var previous: Float = 0
        for tick in 0..<8*Motion.hz {
            let p = show.frame(at:Double(tick)/120,size:V2(1920,1080)).actor
            if p.pawLift>0 && previous==0 { reaches += 1 }
            previous = p.pawLift
        }
        XCTAssertEqual(reaches,1)
    }

    func testGestureDuringInspectionAndReplay() {
        let session = PortraitSession(model:.doudou)
        session.offerPaw()
        XCTAssertEqual(session.mode,.portrait)
        XCTAssertEqual(session.pose,.seated)
        session.orbit(V2(60,0))
        session.zoom(0.12)
        let angle = session.inspectionAngle
        let zoom = session.inspectionZoom
        for _ in 0..<11 { session.advance(seconds:0.1) }
        let high = session.frame().actor
        session.react()
        XCTAssertEqual(session.frame().actor.paws,high.paws)
        session.pause()
        session.advance(seconds:0.1)
        XCTAssertEqual(session.frame().actor.paws,high.paws)
        session.offerPaw()
        XCTAssertFalse(session.paused)
        for _ in 0..<20 { session.advance(seconds:0.1) }
        XCTAssertFalse(session.offeringPaw)
        session.react()
        XCTAssertTrue(session.offeringPaw)
        XCTAssertEqual(session.inspectionAngle,angle)
        XCTAssertEqual(session.inspectionZoom,zoom)
        session.follow()
        XCTAssertFalse(session.offeringPaw)
        session.small(true)
        session.point(V2(935,285))
        for _ in 0..<300 { session.advance(seconds:1.0/120) }
        XCTAssertGreaterThan(session.motion.position.x,5)
        let original = PortraitSession()
        original.offerPaw()
        XCTAssertEqual(original.mode,.demo)
        XCTAssertFalse(original.offeringPaw)
    }
}
