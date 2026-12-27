import XCTest
import Foundation
import simd
import WheatKit
@testable import RedCollarKit

final class FetchTests: XCTestCase {
    func testCursorLandingAndParabola() throws {
        var error:Float=0, endpoint:Float=0
        var total=0
        for compact in [false,true] {
            for size in [V2(604,306),V2(1040,564),V2(384,128),V2(881,1232)] {
                let c=TennisCourt(size:size,compact:compact)
                for x in 0...8 {
                    for y in 0...6 {
                        let at=size*V2(Float(x)/8,Float(y)/6)
                        let held=c.inHand(at,root:.zero)
                        error=max(error,distance(at,c.project(held)),distance(at,c.project(c.unproject(at))))
                        let contact=Approach(c.landing(at),from:.zero,facing:0.712,court:c)
                        XCTAssertLessThanOrEqual(abs(contact.stop.x),c.extent.x+0.0001)
                        XCTAssertLessThanOrEqual(abs(contact.stop.y),c.extent.y+0.0001)
                        let ball=Toss(start:held,end:contact.contact,court:c,throwing:true)
                        XCTAssertEqual(ball.sample(0).point,held)
                        let end=ball.sample(ball.span).point
                        endpoint=max(endpoint,distance(end,raised(contact.contact,TennisBall.radius)))
                        for hit in [ball.duration,ball.duration+ball.first,ball.duration+ball.first+ball.second] {
                            XCTAssertEqual(ball.sample(hit).point.y,TennisBall.radius,accuracy:0.00001)
                            XCTAssertGreaterThanOrEqual(ball.sample(hit-0.0005).point.y,TennisBall.radius)
                            XCTAssertGreaterThanOrEqual(ball.sample(hit+0.0005).point.y,TennisBall.radius)
                        }
                        total+=1
                    }
                }
            }
        }
        print("Tennis checked",total,"projection pairs, max cursor error in pt",error,"landing error",endpoint)
        XCTAssertLessThan(error,0.0005)
        XCTAssertLessThan(endpoint,0.0001)
    }

    func testHandoffKeepsPointerCentreAndRadius() throws {
        var largest:Float=0
        for tiny in [true,false] {
            for size in [V2(604,306),V2(1040,564),V2(1880,874)] {
                let c=TennisCourt(size:size,compact:tiny)
                let radius=Float(tiny ? 16:34)*0.419
                for p in [size*0.5,size*V2(0.921,0.94),size*V2(0.23,0.71),V2(1,1)] {
                    var game=Fetch(court:c)
                    game.press(at:p)
                    game.step()
                    for j in 0...1 {
                        let toy=try XCTUnwrap(game.frame().ball)
                        var absolute=toy.point+raised(game.root,0)
                        absolute.y=max(absolute.y,toy.scale*TennisBall.radius)
                        largest=max(largest,distance(c.project(absolute),p))
                        XCTAssertEqual(toy.scale*TennisBall.radius*c.k,radius,accuracy:0.00001)
                        if j==0 {game.release(at:p)}
                    }
                }
            }
        }
        print("Tennis largest cursor-to-court handoff error in points",largest)
        XCTAssertLessThan(largest,0.0005)
    }

    func testGamePlayAndMouthContact() {
        var peak:Float=0, slip:Float=0, floor:Float=100, closest:Float=100, head:Float=0, paw:Float=0, gap:Float=100
        for small in [false,true] {
            let reel=TennisReel(compact:small)
            var states=[Rally]()
            var previous=reel.moment(-1)
            var held=0
            for (i,game) in reel.samples.enumerated() {
                if states.last != game.phase {states.append(game.phase)}
                let actor=game.actor
                if let p=game.ball {
                    floor=min(floor,p.y)
                    if game.carrying {
                        slip=max(slip,distance(actor.mouthPosition(at:game.root),p))
                        held+=1
                    }
                    if game.phase == .springing && game.age>0.57 && game.age<0.72 {
                        closest=min(closest,distance(actor.mouthPosition(at:game.root),p))
                    }
                }
                XCTAssertNil(game.frame(showPointer:true).cursor)
                XCTAssertNotNil(game.frame(showPointer:true).ball)
                if i==0 {
                    XCTAssertLessThan(distance(previous.root,game.root),0.035)
                    XCTAssertLessThan(abs(previous.actor.wag-game.actor.wag),0.113)
                    XCTAssertLessThan(abs(previous.actor.wagLag-game.actor.wagLag),0.121)
                }
                head=max(head,distance(actor.head,previous.actor.head))
                for j in 0..<4 {
                    let limb=actor.joints(j)
                    XCTAssertGreaterThanOrEqual(actor.paws[j].y,-0.000001)
                    let sole=actor.paws[j].y+0.114+0.187*sin(actor.toes[j])-0.111*cos(actor.toes[j])
                    XCTAssertGreaterThan(sole,-0.001)
                    let last=previous.actor.joints(j)
                    paw=max(paw,distance(actor.paws[j],previous.actor.paws[j]))
                    for k in 0..<3 {peak=max(peak,distance(limb[k],last[k]))}
                    for k in 0..<j {gap=min(gap,distance(actor.paws[k],actor.paws[j]))}
                }
                previous=game
            }
            XCTAssertEqual(states,[.watching,.chasing,.springing,.pleased,.handoff,.watching,.aiming,.chasing,
                                   .springing,.carrying,.giving,.pleased,.handoff,.watching])
            XCTAssertGreaterThan(held,232)
            XCTAssertEqual(previous.retrieved-reel.moment(0).retrieved,1)
            XCTAssertEqual(previous.taps-reel.moment(0).taps,1)
            print("Tennis compact",small,"attached ticks",held,"phases",states.map(\.rawValue).joined(separator:" "))
        }
        print("Tennis 120 Hz peak head",head,"joint",peak,"paw",paw,"closest paw pair",gap,
              "minimum height",floor,"pickup error",closest,"ball slip",slip)
        XCTAssertLessThan(peak,0.174)
        XCTAssertLessThan(paw,0.155)
        XCTAssertLessThan(head,0.071)
        XCTAssertGreaterThan(gap,0.32)
        XCTAssertGreaterThanOrEqual(floor,TennisBall.radius-0.0001)
        XCTAssertLessThan(closest,0.00001)
        XCTAssertLessThan(slip,0.00001)
    }

    func testSubframeContactsAndBite() throws {
        let tape=TennisReel()
        var slip:Float=0, lock:Float=0, samples=0, held=0
        for i in 0..<TennisReel.ticks-1 {
            let before=tape.moment(i), after=tape.moment(i+1)
            let half=tape.frame(at:(Double(i)+0.5)/120,size:V2(960,540))
            let root=try XCTUnwrap(half.ground)
            XCTAssertLessThan(distance(half.actor.head,(before.actor.head+after.actor.head)*0.5),0.00001)
            if before.carrying && after.carrying {
                let ball=try XCTUnwrap(half.ball)
                slip=max(slip,distance(ball.point,half.actor.mouthPosition(at:.zero)))
                held+=1
            }
            for j in 0..<4 where before.actor.paws[j].y==0 && after.actor.paws[j].y==0 {
                let from=before.root+rotate2(plane(before.actor.paws[j]),before.actor.heading)
                let point=root+rotate2(plane(half.actor.paws[j]),half.actor.heading)
                lock=max(lock,distance(from,point))
                samples+=1
            }
        }
        print("Tennis fractional samples",samples,"world lock",lock,"mouth samples",held,"slip",slip)
        XCTAssertGreaterThan(samples,2800)
        XCTAssertGreaterThan(held,300)
        XCTAssertLessThan(slip,0.00001)
        XCTAssertLessThan(lock,0.00002)
    }

    func testTakeControlWhileRunningOrBowing() {
        let s=PortraitSession(model:.tennis)
        s.size=V2(1040,694)
        var paw:Float=0, head:Float=0, drift:Float=0, count=0
        for tiny in [false,true] {
            s.small(tiny)
            for n in 1..<90 {
                s.replay()
                for _ in 0..<(n*2) {s.advance(seconds:0.1)}
                let demo=s.frame()
                s.follow()
                let live=s.frame()
                XCTAssertEqual(s.rally,.watching)
                XCTAssertEqual(demo.actor.head,live.actor.head)
                XCTAssertEqual(demo.actor.paws,live.actor.paws)
                XCTAssertEqual(demo.scale,live.scale,accuracy:0.000001)
                drift=max(drift,length((demo.anchor-live.anchor)*s.size))
                s.point(V2(938,329))
                if n%3==0 {s.quickThrow()}
                var previous=live.actor
                let ticksPerSample=Float(s.playbackRate)*0.5
                for _ in 0..<120 {
                    // Half a 120 Hz interval exercises fractional frames. Compare
                    // speeds per simulation tick across both playback rates.
                    s.advance(seconds:1.0/240)
                    let actor=s.frame().actor
                    head=max(head,distance(previous.head,actor.head)/ticksPerSample)
                    for i in actor.paws.indices {
                        paw=max(paw,distance(previous.paws[i],actor.paws[i])/ticksPerSample)
                    }
                    previous=actor
                }
                count+=1
            }
        }
        print("Tennis takeover",count,"anchor drift in pt",drift,"next half-second head/paw peak",head,paw)
        XCTAssertLessThan(drift,0.0005)
        XCTAssertLessThan(head,0.073)
        XCTAssertLessThan(paw,0.179)
    }

    func testCornersAndResizeDuringFetch() {
        let sizes = [V2(604,306),V2(1040,564),V2(384,128)]
        var count=0
        for i in 0..<18 {
            let c=TennisCourt(size:sizes[i%3],compact:i%3==2)
            var game=Fetch(court:c,position:V2(-0.19,-0.42),heading:0.146)
            let start = V2(0.003,0.544)*c.size
            var end = V2(i%2==0 ? 0.999:0.001,i%4<2 ? 0.999:0.001)*c.size
            if i%5==0 {end=c.size*0.5}
            game.press(at:start)
            game.point(end)
            XCTAssertNotNil(game.guide)
            game.release(at:end)
            let expected=game.retrieved+1
            var redirected=false
            for tick in 0..<3600 {
                if tick==32 && i%3 != 2 {
                    game.resize(TennisCourt(size:c.size*1.14,compact:false))
                    XCTAssertEqual(game.phase,.chasing)
                }
                game.step()
                if game.phase == .carrying && !redirected && i%2==0 {
                    game.retarget(at:V2(0.446,0.635)*game.court.size)
                    game.resize(TennisCourt(size:c.size*1.107,compact:game.court.compact))
                    XCTAssertEqual(game.phase,.carrying)
                    redirected=true
                }
                if game.phase == .pleased {break}
            }
            XCTAssertEqual(game.retrieved,expected,"case \(i) \(game.phase)")
            XCTAssertEqual(game.phase,.pleased)
            count+=1
        }
        print("Tennis completed",count,"corner, centre, resize and redirect trips")
    }

    func testGazeAndGesturePriority() {
        let s=PortraitSession(model:.tennis)
        s.inspect()
        let head=s.frame().actor
        s.point(V2(932,103))
        for _ in 0..<6 {s.advance(seconds:1.0/120)}
        let first=s.frame().actor
        XCTAssertLessThan(first.glance.x,-0.29)
        XCTAssertGreaterThan(first.glance.y,0.32)
        XCTAssertLessThan(abs(head.yaw-first.yaw),0.061)
        for _ in 0..<40 {s.advance(seconds:1.0/120)}
        XCTAssertLessThan(s.frame().actor.yaw,first.yaw-0.057)
        s.offerPaw()
        for _ in 0..<163 {s.advance(seconds:1.0/120)}
        XCTAssertTrue(s.offeringPaw)
        XCTAssertGreaterThan(s.frame().actor.pawLift,0.91)
        XCTAssertNil(s.frame().ball)
        s.follow()
        s.point(V2(828,243))
        s.beginBall(at:V2(828,243))
        s.pause()
        XCTAssertEqual(s.rally,.watching)
        s.releaseBall(at:V2(125,229))
        XCTAssertEqual(s.rally,.watching)
        s.replay()
        s.step(-1)
        XCTAssertEqual(s.tick,TennisReel.ticks-2)
        s.step(1)
        XCTAssertEqual(s.tick,0)
        s.quickThrow()
        XCTAssertEqual(s.rally,.chasing)
        s.inspect(.resting)
        XCTAssertNil(s.rally)
        XCTAssertTrue(s.frame().actor.reclining)
    }

    func testGreenSeamAndCompactReadability() throws {
        let artist=try Artist(model:.tennis)
        for side in [16,34,68] {
            let pixels=try artist.cursorPixels(side:side,targeting:false)
            XCTAssertEqual(pixels[3],0)
            let centre=4*(side*side/2+side/2)
            XCTAssertEqual(pixels[centre+3],255)
            var white=[0,0], green=0
            for i in stride(from:0,to:pixels.count,by:4) {
                let b=Int(pixels[i]),g=Int(pixels[i+1]),r=Int(pixels[i+2])
                if g>b+62 && g>r+17 {green+=1}
                if min(r,g,b)>174 {white[(i/4)%side<side/2 ? 0:1]+=1}
            }
            print("Cursor",side,"green",green,"white seam halves",white)
            XCTAssertGreaterThan(green,side*side/5)
            XCTAssertGreaterThan(white.min()!,0)
        }
        let reel=TennisReel(compact:true)
        var leastRed=10000,leastGreen=10000,leastDark=10000
        for time in [0.0,0.9,1.68,2.7,3.36,4.55,6.14,7.31,7.92,8.91,10.32,11.4,12.03,13.74,15.2,17.55] {
            let f=reel.frame(at:time,size:V2(384,128))
            XCTAssertEqual(f.scale*128,Showcase.compactPoints,accuracy:0.00001)
            let data=try artist.render(f,width:384,height:128,quality:0)
            var red=0,green=0,dark=0
            for i in stride(from:0,to:data.count,by:4) {
                let b=Int(data[i]),g=Int(data[i+1]),r=Int(data[i+2])
                if r>max(g,b)+60 && r>87 {red+=1}
                if g>b+71 && g>r+12 && g>113 {green+=1}
                if max(b,r,g)<109 {dark+=1}
            }
            leastRed=min(leastRed,red);leastGreen=min(leastGreen,green);leastDark=min(leastDark,dark)
        }
        print("Compact minimum red",leastRed,"green",leastGreen,"coat",leastDark)
        XCTAssertGreaterThanOrEqual(leastRed,3)
        XCTAssertGreaterThanOrEqual(leastGreen,5)
        XCTAssertGreaterThan(leastDark,71)
    }
}
