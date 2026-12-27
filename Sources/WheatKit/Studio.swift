import Foundation
import simd

/// AppKit passes pointer positions only from the preview's local tracking area.
/// Points, not pixels, define the compact preview on both 1× and Retina displays.
public final class Studio {
    public var size = V2(960,650)
    public var compact = false {
        didSet {
            if !automatic && paused && compact != oldValue { resizeLive(to:goalScale) }
        }
    }
    public var paused = false
    public private(set) var automatic = true
    public private(set) var action = Action.idle
    public private(set) var live = Motion()
    private let tape = Demonstration()
    private var ticks = 0
    private var last: Sample
    private var aim: V2?
    private var manualScale: Float = 0
    private var previousSize = V2.zero
    private var idleAge: Float = 0
    private var residual: Double = 0
    private let top: Float = 44
    private let bottom: Float = 87
    private let angle: Float = 0.276
    public static let compactPoints: Float = 13.0
    public init() { last = tape.samples[0] }

    public func replay() {
        paused=false
        automatic=true
        ticks=0
        residual=0
        aim=nil
        last=tape.samples[0]
    }
    public func stepFrame(_ offset: Int) {
        if !automatic { replay() }
        paused=true
        let cycle=Demonstration.count
        ticks=(ticks+2*offset+cycle)%cycle
        last=tape.samples[ticks]
    }

    public func follow() {
        guard automatic else { paused=false; return }
        let shot = current()
        automatic=false
        paused=false
        aim=nil
        live=last.actor
        idleAge=0
        manualScale=compact ? Self.compactPoints : shot.scale*size.y
        let center = liveCenter(manualScale)
        let origin = (shot.dog*size.y-center)/manualScale
        let adjusted = V2(origin.x,origin.y/sin(angle))
        live.translate(adjusted-live.position)
        residual=0
        previousSize=size
    }

    public func point(_ p: V2) {
        aim=p
        idleAge=0
    }
    public func leave() { aim=nil }

    private var available: Float { max(120,size.y-top-bottom) }
    private var goalScale: Float { compact ? Self.compactPoints : min(available/5.90,size.x/10.48) }
    private func liveCenter(_ k: Float) -> V2 { V2(size.x*0.5,top+available*0.5+1.29*k) }
    private func range(_ k: Float) -> SIMD4<Float> {
        let cx = max(0.1,size.x*0.5/k-2.25)
        let cy = liveCenter(k).y
        let minY = min(-0.05,(top+3.32*k-cy)/(sin(angle)*k))
        let maxY = max(0.05,(size.y-bottom-0.65*k-cy)/(sin(angle)*k))
        return SIMD4(-cx,minY,cx,maxY)
    }
    private func resizeLive(to scale:Float) {
        guard manualScale != scale || size != previousSize else {return}
        let bounds=range(scale)
        let shift=live.position*(manualScale/scale)
        let constrained=V2(clamp(shift.x,bounds.x,bounds.z),clamp(shift.y,bounds.y,bounds.w))
        live.translate(constrained-live.position)
        manualScale=scale
        previousSize=size
    }

    private func manualStep() {
        let dt=Motion.dt
        idleAge += dt
        let zoom=goalScale
        let eased=zoom+(manualScale-zoom)*exp(-14*dt)
        resizeLive(to:abs(zoom-eased)<0.025 ? zoom : eased)
        let scale=manualScale
        let centre = liveCenter(scale)
        let bounds = range(scale)
        let heading = V2(cos(live.heading),sin(live.heading))
        var destination = live.position + heading*Motion.homeRadius
        var focus: Float = 0
        if let p=aim {
            let pointer=(p-centre)/scale
            let world=V2(pointer.x,(pointer.y+1.28*cos(angle))/sin(angle))
            let delta=world-live.position
            let unit=delta/max(length(delta),0.0001)
            let stop=world-unit*min(length(delta),Motion.homeRadius)
            let root = V2(clamp(stop.x,bounds.x,bounds.z),clamp(stop.y,bounds.y,bounds.w))
            let toward = root-live.position
            let aimed = length(toward)>0.15 ? normalize(toward) : unit
            destination = root+aimed*min(length(delta),Motion.homeRadius)
            focus=clamp((live.position.y*sin(angle)-pointer.y-1.23)*0.53,-1,1)
            if length(delta)<0.275 { destination=live.position }
        }
        live.step(toward:destination,time:Float(ticks%Demonstration.count)*dt,
                  focus:focus,interest:ease(0.28,1.47,idleAge),boundary:bounds,allowBound:compact && manualScale<16)
    }

    public func advance(seconds: Double) {
        guard !paused else { return }
        let bounded = min(0.075,max(0,seconds))
        let moving = !automatic && (live.speed>0.02 || abs(live.turnRate)>0.1 || idleAge<0.1)
        let rate: Double = moving ? (compact ? 1.39 : 1.125) : 1
        residual += bounded*Double(Motion.hz)*rate
        while residual>=1 {
            residual-=1
            ticks=(ticks+1)%Demonstration.count
            if automatic { last=tape.samples[ticks] }
            else { manualStep() }
        }
    }

    public func current() -> Shot {
        var shot = Shot()
        if automatic {
            let h=available
            shot=last.shot(aspect:size.x/h,compactScale:compact ? Self.compactPoints/h : nil)
            shot.dog=(shot.dog*h+V2(0,top))/size.y
            if let target=shot.target { shot.target=(target*h+V2(0,top))/size.y }
            shot.scale*=h/size.y
            action=last.actor.action
        } else {
            if paused && size != previousSize {resizeLive(to:goalScale)}
            let k=manualScale
            shot.pose=live.pose
            shot.scale=k/size.y
            shot.elevation=angle
            shot.dog = (liveCenter(k)+V2(live.position.x,live.position.y*sin(angle))*k)/size.y
            shot.groundOffset=live.position
            shot.compact=compact
            action=live.action
        }
        return shot
    }
}
