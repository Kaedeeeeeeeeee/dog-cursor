import AppKit
import RedCollarKit

/// AppKit owns the cursor rectangle and restores the previous cursor when it
/// ceases to apply. No stack pushes, hide counts or global mouse listeners.
final class TennisCursor {
    let ball: NSCursor
    let small: NSCursor
    let target: NSCursor

    init?(artist: Artist) {
        guard artist.model == .tennis else { return nil }
        func make(_ side: Int, _ aiming: Bool) -> NSCursor? {
            let size = NSSize(width:side,height:side)
            let image = NSImage(size:size)
            for scale in [1,2] {
                let n=scale*side
                guard let bytes=try? artist.cursorPixels(side:n,targeting:aiming),
                      let provider=CGDataProvider(data:bytes as CFData),
                      let rgb=CGColorSpace(name:CGColorSpace.sRGB) else { return nil }
                let order = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
                guard let cg=CGImage(width:n,height:n,bitsPerComponent:8,bitsPerPixel:32,
                    bytesPerRow:n*4,space:rgb,bitmapInfo:.init(rawValue:order),provider:provider,
                    decode:nil,shouldInterpolate:true,intent:.defaultIntent) else { return nil }
                let rep=NSBitmapImageRep(cgImage:cg)
                rep.size=size
                image.addRepresentation(rep)
            }
            return NSCursor(image:image,hotSpot:NSPoint(x:size.width/2,y:size.height/2))
        }
        guard let main=make(TennisPointer.full,false), let tiny=make(TennisPointer.small,false),
              let dot=make(TennisPointer.target,true) else { return nil }
        ball=main
        small=tiny
        target=dot
    }
    func cursor(_ session: PortraitSession) -> NSCursor {
        if session.targetsBall { return target }
        return session.compact ? small : ball
    }
}
