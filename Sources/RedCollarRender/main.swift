import Foundation
import RedCollarKit

let args = Array(CommandLine.arguments.dropFirst())
func option(_ flag: String, _ value: String) -> String {
    if let i=args.firstIndex(of:"--"+flag), args.indices.contains(i+1) { return args[i+1] }
    return value
}
func num(_ flag: String, _ value: Int) -> Int { Int(option(flag,"")) ?? value }
func val(_ flag: String, _ value: Float) -> Float { Float(option(flag,"")) ?? value }
func has(_ flag: String) -> Bool { args.contains("--"+flag) }
func report(_ text: String) { FileHandle.standardError.write(Data((text+"\n").utf8)) }

func main() throws {
    let start = Date()
    let artist = try Artist(model:has("tennis") ? .tennis : (has("doudou") ? .doudou : .redCollar))
    report("\(artist.device.name) · \(artist.indexCount/3) triangles · \(artist.hairCount) hairs")
    let w = num("w",960), h = num("h",840)
    let q = num("q",1)
    let path = URL(fileURLWithPath:option("out",".qa/portrait"))
    let shots = option("view","front,side,glance,three,full").components(separatedBy:",")
    var count = 0
    if has("compare") {
        let board=try StrideBoard(artist:artist)
        let first=Double(val("time",0))
        let total=num("count",has("movie") ? Int(120*StrideComparison.duration) : 1)
        for n in 0..<total {
            let pixels=try board.render(first+Double(n)/120,quality:q)
            if has("movie") { try FileHandle.standardOutput.write(contentsOf:pixels) }
            else { try Artist.save(pixels,width:StrideBoard.width,height:StrideBoard.height,to:path) }
        }
        report(String(format:"%d matched frames %.1f ms/frame",total,Date().timeIntervalSince(start)*1000/Double(total)))
        return
    }
    if has("movie") || has("sequence") || has("demo") {
        let show = Showcase(model: artist.model)
        let small = has("small")
        let fps = num("fps",60)
        let paw = artist.model.isDoudou && has("paw")
        let stride = has("stride") ? StrideComparison() : nil
        let court = artist.model == .tennis && !paw && stride == nil ? TennisReel(compact:small) : nil
        let span = paw ? 4 : court != nil ? TennisReel.seconds : (show.duration-(small ? show.intro:0))
        let total = num("count",has("demo") ? 1 : stride != nil ? Int(StrideComparison.duration*Double(fps)) : span*fps)
        let first = Double(val("time",0))
        let clock = Date()
        for i in 0..<total {
            let seconds = first+Double(i)/Double(fps)
            let f: PortraitFrame
            if let stride { f = stride.frame(at:seconds,revised:artist.model == .tennis) }
            else if let court,has("portrait") {
                guard var close=court.retrieval(at:seconds,facing:val("heading",1.16)) else {
                    report("Select a time when the ball is in the mouth.")
                    exit(2)
                }
                close.elevation=val("elev",close.elevation)
                close.scale=val("scale",close.scale)
                close.focus.y=val("y",close.focus.y)
                f=close
            }
            else if let court {
                var play=court.frame(at:seconds,size:SIMD2(Float(w),Float(h)))
                play.scale=val("scale",play.scale)
                play.anchor.x=val("anchorX",play.anchor.x)
                play.anchor.y=val("anchorY",play.anchor.y)
                f=play
            }
            else if paw { f = .greetingLoop(at:Float(seconds)) }
            else { f = show.frame(at:seconds,size:SIMD2(Float(w),Float(h)),small:small) }
            let data = try artist.render(f,width:w,height:h,quality:q)
            if has("movie") {
                try FileHandle.standardOutput.write(contentsOf:data)
            } else {
                let url = has("sequence") ? path.appendingPathComponent(String(format:"%04d.png",i)) : path
                try Artist.save(data,width:w,height:h,to:url)
            }
            count += 1
        }
        report(String(format:"%d frames %.1f ms/frame",count,Date().timeIntervalSince(clock)*1000/Double(count)))
        return
    }
    for view in shots {
        var frame = view == "hello" ? PortraitFrame.greeting(at:val("time",1.43)) : PortraitFrame.study(view)
        frame.actor.heading = val("heading",frame.actor.heading)
        frame.actor.yaw = val("yaw",frame.actor.yaw)
        frame.actor.pitch = val("pitch",frame.actor.pitch)
        frame.actor.roll = val("roll",frame.actor.roll)
        frame.actor.glance.x = val("gaze",frame.actor.glance.x)
        frame.actor.blink = val("blink",frame.actor.blink)
        frame.actor.smile = val("smile",frame.actor.smile)
        frame.elevation = val("elev",frame.elevation)
        frame.scale = val("scale",frame.scale)
        frame.focus.x = val("x",frame.focus.x)
        frame.focus.y = val("y",frame.focus.y)
        frame.focalLength = val("distance",frame.focalLength)
        let data = try artist.render(frame,width:w,height:h,quality:q)
        let destination = path.pathExtension=="png" ? path : path.appendingPathComponent(view+".png")
        try Artist.save(data,width:w,height:h,to:destination)
        count += 1
    }
    report(String(format:"%d frames %.1f ms",count,Date().timeIntervalSince(start)*1000))
}
do { try main() } catch { report("Error \(error)"); exit(1) }
