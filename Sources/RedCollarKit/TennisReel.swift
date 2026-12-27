import Foundation
import simd
import WheatKit

/// Pre-roll two cycles so the hands-off demo is also a loop. Only the mouse input
/// is choreographed. The motor, pad scheduler and fetch actions are live.
public struct TennisReel {
    public static let seconds = 18
    public static let ticks = seconds*Motion.hz
    let samples: [Fetch]
    public let compact: Bool

    public init(compact: Bool = false) {
        self.compact=compact
        let court = TennisCourt(size:compact ? V2(384,128) : V2(960,540),compact:compact)
        let spread: Float = compact ? 1.291:1
        let home = court.project(V3(2.11*spread,1.809,0.937))
        let lure = court.project(V3(-0.972*spread,2.11,1.419))
        let floor = court.project(V3(-4.07*spread,0.965,0.288))
        let toss = court.project(V3(-3.733*spread,1.749,0.341))
        let landing = court.project(V3(4.453*spread,TennisBall.radius,-0.357))
        let eye = court.project(V3(1.97*spread,2.71,0.818))
        var game=Fetch(court:court,position:V2(0.345,0.039),heading:0.213,clockPeriod:Self.seconds)
        var frames=[Fetch]()
        frames.reserveCapacity(Self.ticks)
        for tick in (-2*Self.ticks)..<Self.ticks {
            let n=(tick+2*Self.ticks)%Self.ticks
            let time=Float(n)*Motion.dt
            func gesture(_ p: V2,_ q: V2,from begin: Float, to end: Float, arc: Float=0) -> V2 {
                let t=smooth(begin,end,time)
                return p+(q-p)*t-V2(0,arc*court.k*4*t*(1-t))
            }
            if n<99 {
                game.point(gesture(home,lure,from:0.123,to:0.814,arc:compact ? 1.67:0.731))
            } else if n<192 {
                game.point(gesture(lure,floor,from:0.971,to:1.587,arc:0.121))
            } else if n==192 {
                game.press(at:floor)
                game.release(at:floor)
            } else if n>686 && n<762 {
                game.point(gesture(floor,toss,from:5.72,to:6.301,arc:0.221))
            } else if n==762 {
                game.press(at:toss)
            } else if n>762 && n<871 {
                game.point(gesture(toss,landing,from:6.391,to:7.055,arc:0.556))
            } else if n==871 {
                game.release(at:landing)
            } else if n>=901 && n<1030 {
                // Move the hand back to the near side after release.
                game.point(gesture(landing,toss,from:7.601,to:8.515))
            } else if n>=1764 && n<1976 {
                game.point(gesture(toss,eye,from:14.854,to:16.462,arc:compact ? 1.70:0.576))
            } else if n>=1976 {
                game.point(gesture(eye,home,from:16.58,to:17.23))
            }
            game.step()
            if tick>=0 { frames.append(game) }
        }
        samples=frames
    }

    func moment(_ tick: Int) -> Fetch {
        samples[(tick%Self.ticks+Self.ticks)%Self.ticks]
    }

    /// Orbit the camera around a real retrieval frame for a closer view of
    /// the grip. Preserve the attachment in local muzzle space as it turns.
    public func retrieval(at seconds: Double, facing: Float) -> PortraitFrame? {
        let game=moment(Int((seconds*Double(Motion.hz)).rounded()))
        guard game.carrying else { return nil }
        var out=game.frame(showPointer:true)
        out.actor.heading=facing
        out.ball?.point=out.actor.mouthPosition(at:.zero)
        out.ball?.mark=nil
        out.ball?.scale=1
        out.anchor=V2(repeating:0.5)
        out.ground=nil
        out.scale=0.491
        out.elevation=0.023
        out.focalLength=4.96
        out.focus=out.actor.head+V3(0.118,-0.245,0)
        return out
    }

    public func frame(at seconds: Double, size: V2) -> PortraitFrame {
        let sample=seconds*Double(Motion.hz)
        // Exact captured ticks must survive the seconds -> sample conversion.
        let exact=abs(sample-sample.rounded())<1e-7 ? sample.rounded():sample
        let index=Int(floor(exact))
        let fraction=Float(exact-floor(exact))
        let game=moment(index)
        var out=game.frame(showPointer:true)
        if fraction>0.00001 {
            out.interpolate(to:moment(index+1).frame(showPointer:true),fraction:fraction)
        }
        let k=TennisCourt(size:size,compact:compact).k
        out.scale=k/size.y
        out.anchor=V2(repeating:0.5)+(out.ground ?? game.root)*V2(1,sin(TennisCourt.angle))*k/size
        return out
    }
}
