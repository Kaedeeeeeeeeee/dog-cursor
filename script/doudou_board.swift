#!/usr/bin/env swift
// Only the engine's PNGs enter this contact sheet. Each pair is placed
// at exactly the same pixel size, with no per-model fitting or cropping.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let files = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let width = 2054, height = 2608
let space = CGColorSpace(name:CGColorSpace.sRGB)!
guard let bitmap = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                             space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("Could not allocate the comparison board") }
bitmap.setFillColor(CGColor(srgbRed:0.997,green:0.993,blue:0.983,alpha:1))
bitmap.fill(CGRect(x:0,y:0,width:width,height:height))
bitmap.interpolationQuality = .high
NSGraphicsContext.current = NSGraphicsContext(cgContext:bitmap,flipped:false)

func label(_ text: String,_ center: CGFloat,_ color: NSColor) {
    let title = NSAttributedString(string:text,attributes:[
        .font:NSFont.systemFont(ofSize:49,weight:.semibold),.foregroundColor:color,.kern:1.3
    ])
    let size = title.size()
    title.draw(at:NSPoint(x:round(center-size.width/2),y:round(CGFloat(height)-64-size.height/2)))
}

func place(_ file: String, x: Int, top: Int, h: Int) {
    let url = files.appendingPathComponent(file+".png")
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
          let image = CGImageSourceCreateImageAtIndex(source,0,nil)
    else { fatalError("Missing view \(file)") }
    precondition(abs(Double(image.width)/Double(image.height)-1000.0/Double(h))<0.002)
    bitmap.draw(image,in:CGRect(x:x,y:height-top-h,width:1000,height:h))
}

label("第一版",520,NSColor(srgbRed:0.304,green:0.274,blue:0.245,alpha:1))
label("豆豆 · 第二版",1534,NSColor(srgbRed:0.684,green:0.104,blue:0.130,alpha:1))
for (prefix,x) in [("before",20),("Doudou",1034)] {
    place(prefix+"-front",x:x,top:128,h:900)
    place(prefix+"-full",x:x,top:1042,h:664)
    place(prefix+"-matched",x:x,top:1720,h:868)
}
let dest = files.appendingPathComponent("Doudou-compare.png")
guard let writer = CGImageDestinationCreateWithURL(dest as CFURL,UTType.png.identifier as CFString,1,nil),
      let board = bitmap.makeImage() else { fatalError("Unable to encode PNG") }
CGImageDestinationAddImage(writer,board,nil)
precondition(CGImageDestinationFinalize(writer))
