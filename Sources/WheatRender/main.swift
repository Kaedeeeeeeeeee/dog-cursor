import Foundation
import WheatKit
import simd

let args = Array(CommandLine.arguments.dropFirst())
func option(_ flag: String,_ fallback: String) -> String {
    if let i = args.firstIndex(of: "--"+flag), args.indices.contains(i+1) { return args[i+1] }
    return fallback
}
func f(_ flag: String,_ fallback: Float) -> Float { Float(option(flag,"")) ?? fallback }
func n(_ flag: String,_ fallback: Int) -> Int { Int(option(flag,"")) ?? fallback }
func has(_ flag: String) -> Bool { args.contains("--"+flag) }
func report(_ value: String) {
    FileHandle.standardError.write(Data((value+"\n").utf8))
}

func diagnose(_ tape: Demonstration) {
    let samples = tape.samples
    var counts: [Action:Int] = [:]
    var lock: Float = 0, maxReach: Float = 0, maxTravel: Float = 0
    var last = samples.last!.actor
    for (i,item) in samples.enumerated() {
        let a=item.actor
        counts[a.action,default:0] += 1
        var contact = ""
        for j in 0..<4 {
            let current = a.feet[j], previous = last.feet[j]
            let travel = length(current.position-previous.position)
            let reach = length(V2(a.pose.paws[j].x,a.pose.paws[j].z)-Motion.sockets[j])
            maxReach=max(maxReach,reach)
            maxTravel=max(maxTravel,travel)
            if previous.planted && current.planted { lock=max(lock,travel) }
            contact += current.planted ? "■" : "·"
        }
        if i % n("skip",24)==0 {
            let s = item.shot(aspect:16/9)
            print(String(format:"%5.2f  %@   %5.2f %5.2f  ∠%5.0f°  %5.2f/s  %5.2f rad/s  %@  aim %.2f %.2f",
                         item.time,a.action.rawValue,a.position.x,a.position.y,a.heading*180/Float.pi,
                         a.speed,a.turnRate,contact,s.target!.x/(16/9),s.target!.y))
        }
        last=a
    }
    for action in Action.allCases { print(action.rawValue, String(format:"%.3fs",Double(counts[action] ?? 0)/Double(Motion.hz))) }
    print("max planted displacement",lock,"max reach",maxReach,"max paw travel per tick",maxTravel)
}

func main() throws {
    let tape = Demonstration()
    if has("probe") { diagnose(tape); return }
    let painter = try Painter()
    let w = n("w",1200), h = n("h",800), q = n("q",2)
    var shot = Shot()
    shot.dog = V2(f("x",Float(w)/Float(h)/2),f("y",0.83))
    shot.scale = f("scale",0.265)
    shot.pose.heading = f("yaw",0.5)
    shot.pose.headYaw = f("look",0.36)
    shot.pose.headPitch = f("pitch",0.065)
    shot.pose.headRoll = f("roll",-0.08)
    shot.pose.smile = f("smile",0.9)
    shot.pose.blink = f("blink",0)
    shot.elevation = f("elev",0.275)
    if has("icon") {
        shot.dog=V2(0.48,1.079)
        shot.scale=0.368
        shot.elevation=0.14
        shot.pose.heading=Float.pi/2
        shot.pose.headYaw=0
        shot.pose.headRoll = -0.09
        shot.backdrop=1
    }
    let start = Date()
    let fps = n("fps",60)
    let count = n("count",has("movie") ? Demonstration.seconds*fps : 1)
    for i in 0..<count {
        if has("demo") || has("movie") {
            let t = Double(f("time",0))+Double(i)/Double(fps)
            let tiny: Float? = has("small") ? Float(13)/Float(h) : nil
            shot = tape.at(t).shot(aspect:Float(w)/Float(h),compactScale:tiny)
        }
        let frame = try painter.render(shot,width:w,height:h,quality:q)
        if has("movie") { try FileHandle.standardOutput.write(contentsOf:frame) }
        else if has("sequence") || i == count-1 {
            let path = option("out",".qa/dog.png")
            let output = has("sequence") ? path+String(format:"/%04d.png",i) : path
            try Painter.savePNG(frame,width:w,height:h,to: URL(fileURLWithPath:output))
        }
    }
    report(String(format:"%d frames %.1f ms/frame",count,Date().timeIntervalSince(start)*1000/Double(count)))
}
do { try main() } catch { report("Render error \(error)");exit(1) }
