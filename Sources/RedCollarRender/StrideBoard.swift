import AppKit
import RedCollarKit

/// Render both sides before combining them. The enlargement is a pixel crop
/// of the corresponding full-body render, never a separate pose or retime.
final class StrideBoard {
    static let width=1920, height=1080
    static let sourceWidth=1440, sourceHeight=900
    static let insert=CGRect(x:327,y:535,width:952,height:328)
    private let compare=StrideComparison()
    private let v2: Artist
    private let v3: Artist
    private let paper=NSColor(srgbRed:0.997,green:0.991,blue:0.977,alpha:1)
    private let graphite=NSColor(srgbRed:0.274,green:0.243,blue:0.216,alpha:1)
    private let accent=NSColor(srgbRed:0.688,green:0.081,blue:0.123,alpha:1)
    private let track=NSColor(srgbRed:0.899,green:0.877,blue:0.844,alpha:1)
    private let space=CGColorSpace(name:CGColorSpace.sRGB)!
    private let info=CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    private let canvas: CGContext

    init(artist:Artist) throws {
        precondition(artist.model == .tennis)
        v2=try Artist(model:.doudou)
        v3=artist
        canvas=CGContext(data:nil,width:Self.width,height:Self.height,bitsPerComponent:8,
                         bytesPerRow:Self.width*4,space:space,bitmapInfo:info)!
    }
    private func label(_ value:String, x:CGFloat, y:CGFloat, size:CGFloat, ink:NSColor, heavy: Bool = true) {
        let string=NSAttributedString(string:value,attributes:[
            .font:NSFont.systemFont(ofSize:size,weight:heavy ? .semibold : .medium),
            .foregroundColor:ink,
            .kern:0.36
        ])
        let m=string.size()
        string.draw(at:NSPoint(x:round(x-0.5*m.width),y:round(1080-y-0.5*m.height)))
    }

    func render(_ t:Double, quality:Int) throws -> Data {
        let w=Self.sourceWidth, h=Self.sourceHeight
        return try autoreleasepool {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current=NSGraphicsContext(cgContext:canvas,flipped:false)
            canvas.setFillColor(paper.cgColor)
            canvas.fill(CGRect(x:0,y:0,width:1920,height:1080))
            for (index,artist) in [v2,v3].enumerated() {
                let pose=compare.frame(at:t,revised:index==1)
                let data=try artist.render(pose,width:w,height:h,quality:quality)
                let provider=CGDataProvider(data:data as CFData)!
                let source=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
                    space:space,bitmapInfo:CGBitmapInfo(rawValue:info),provider:provider,decode:nil,
                    shouldInterpolate:true,intent:.defaultIntent)!
                let x=6+956*index
                canvas.interpolationQuality = .high
                canvas.draw(source,in:CGRect(x:x,y:406,width:952,height:595))
                canvas.draw(source.cropping(to:Self.insert)!,in:CGRect(x:x,y:72,width:952,height:328))
            }
            label("第二版",x:482,y:39,size:38,ink:graphite)
            label("豆豆 · 新版",x:1438,y:39,size:38,ink:accent)
            label("侧面   /   0.25×",x:960,y:39,size:26,ink:graphite.withAlphaComponent(0.72),heavy:false)
            let phases=[0,1.67,2.58,3.69,StrideComparison.duration]
            let names=["慢走","小跑","奔跑","急停"]
            for i in names.indices {
                let x=22+CGFloat(i)*472
                let fraction=max(0,min(1,(t-phases[i])/(phases[i+1]-phases[i])))
                let active=t>=phases[i] && t<phases[i+1]
                canvas.setFillColor(track.cgColor)
                canvas.fill(CGRect(x:x,y:56,width:460,height:5))
                canvas.setFillColor(accent.cgColor)
                canvas.fill(CGRect(x:x,y:56,width:460*fraction,height:5))
                label(names[i],x:x+230,y:1046,size:29,ink:active ? accent:graphite.withAlphaComponent(0.625),heavy:active)
            }
            return Data(bytes:canvas.data!,count:Self.width*Self.height*4)
        }
    }
}
