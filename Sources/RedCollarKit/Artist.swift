import Foundation
import Metal
import QuartzCore
import simd
import WheatKit

/// The same render graph drives the live view, PNG shots and video frames.
/// A depth pass for the key light precedes the seamless background, skinned
/// mesh and individually curved coat filaments. No reference photos at runtime.
public final class Artist {
    public let model: PortraitModel
    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let surfaces, fibers, depth, stage, reduce: MTLRenderPipelineState
    private let ball, guide: MTLRenderPipelineState?
    private let write: MTLDepthStencilState
    private let shape, indices, hairs: MTLBuffer
    public let indexCount, hairCount: Int
    private static let compactStep = 20
    private let desktopOnly: Bool
    private let samples: Int
    private var shadow: MTLTexture
    private let pending = DispatchSemaphore(value:2)
    private var film, color, z, output: MTLTexture?

    /// Desktop draws use every twentieth filament. Keep just those roots in
    /// memory, and load a full artist only if the game window is opened.
    public init(model: PortraitModel = .redCollar, desktopOnly: Bool = false) throws {
        self.desktopOnly = desktopOnly
        self.model = model
        guard let gpu = MTLCreateSystemDefaultDevice(), let q = gpu.makeCommandQueue() else {
            throw DrawingError.metalUnavailable
        }
        device = gpu
        queue = q
        let aa = gpu.supportsTextureSampleCount(4) ? 4 : 2
        samples = aa
        guard let source = Bundle.module.url(forResource:"Portrait",withExtension:"metal") else {
            throw DrawingError.missingShader
        }
        let options = MTLCompileOptions()
        options.preprocessorMacros = ["DOUDOU": NSNumber(value:model.isDoudou ? 1 : 0)]
        let library = try gpu.makeLibrary(source:String(contentsOf:source,encoding:.utf8),options:options)
        func pipeline(_ v: String, _ f: String? = nil, down: Bool = false) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.label = "RedCollar · \(v)"
            d.vertexFunction = library.makeFunction(name:v)
            if let f {
                d.fragmentFunction = library.makeFunction(name:f)
                d.colorAttachments[0].pixelFormat = .bgra8Unorm
                d.rasterSampleCount = down ? 1 : aa
            }
            if !down { d.depthAttachmentPixelFormat = .depth32Float }
            return try gpu.makeRenderPipelineState(descriptor:d)
        }
        depth = try pipeline("depthPass")
        surfaces = try pipeline("surface","finish")
        fibers = try pipeline("comb","fiber")
        stage = try pipeline("backdrop","stage")
        reduce = try pipeline("backdrop","downsample",down:true)
        ball = model == .tennis ? try pipeline("tennis","felt") : nil
        guide = model == .tennis ? try pipeline("guidePoint","trail") : nil
        let desc = MTLDepthStencilDescriptor()
        desc.depthCompareFunction = .lessEqual
        desc.isDepthWriteEnabled = true
        guard let write = gpu.makeDepthStencilState(descriptor:desc) else { throw DrawingError.pipelineCreation }
        self.write = write
        shadow = try Self.attachment(gpu,384,384,.depth32Float,1)
        let dog = Sculpt(model:model, strandStep:desktopOnly ? Self.compactStep : 1)
        indexCount = dog.triangles.count
        hairCount = dog.strands.count
        func upload<T>(_ array: [T]) throws -> MTLBuffer {
            guard let buffer = array.withUnsafeBytes({ gpu.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared) })
            else { throw DrawingError.textureCreation }
            return buffer
        }
        shape = try upload(dog.vertices)
        indices = try upload(dog.triangles)
        hairs = try upload(dog.strands)
    }

    private static func attachment(_ gpu: MTLDevice, _ w: Int, _ h: Int, _ format: MTLPixelFormat,
                                   _ samples: Int, readable: Bool = false) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:w,height:h,mipmapped:false)
        if samples>1 {
            d.textureType = .type2DMultisample
            d.sampleCount = samples
            d.storageMode = .memoryless
            d.usage = .renderTarget
        } else {
            d.storageMode = readable ? .shared : .private
            d.usage = [.renderTarget,.shaderRead]
        }
        guard let texture = gpu.makeTexture(descriptor:d) else { throw DrawingError.textureCreation }
        return texture
    }

    private func encode(_ frame: PortraitFrame, _ target: MTLTexture, _ quality: Int) throws -> MTLCommandBuffer {
        let shadowSide = frame.desktop || frame.cursorOnly > 0 ? 384 : 1536
        if shadow.width != shadowSide {
            shadow = try Self.attachment(device,shadowSide,shadowSide,.depth32Float,1)
        }
        // Give low-density windows the same effective sampling as a Retina
        // window. The cap bounds the extra work to the ordinary drawable budget.
        let smallDrawable = max(target.width,target.height)<=1120 && target.width*target.height<=981_000
        let refineLive = model.isDoudou && quality==0 && !frame.compact && smallDrawable
        let factor = quality>1 || refineLive ? 2 : 1
        let width = target.width*factor, height = target.height*factor
        if color?.width != width || color?.height != height {
            color = try Self.attachment(device,width,height,.bgra8Unorm,samples)
            z = try Self.attachment(device,width,height,.depth32Float,samples)
        }
        if factor>1 && (film?.width != width || film?.height != height) {
            film = try Self.attachment(device,width,height,.bgra8Unorm,1)
        }
        let dog = frame.actor
        let transforms = dog.skin(model:model)
        let size = V2(Float(width),Float(height))
        let k = frame.scale*size.y
        let center = size*frame.anchor
        let cursor = (frame.cursor ?? .zero)*size
        let stride: Float
        if desktopOnly { stride = 1 }
        else if quality == 0 { stride = frame.compact ? Float(Self.compactStep) : (refineLive ? 3 : 4) }
        else { stride = frame.compact ? 8 : 1 }
        let count = quality == 0 ? 3 : 4
        let ease = model.isDoudou ? 0.123*smooth(0.172,0.97,dog.smile) : 0
        let blink = dog.blink + (1-dog.blink)*ease
        var camera: [F4] = [
            F4(size.x,size.y,k,frame.focalLength),
            F4(center.x,center.y,sin(frame.elevation),cos(frame.elevation)),
            F4(frame.focus,frame.icon ? 1 : 0),
            F4(cos(dog.heading),sin(dog.heading),blink,frame.compact ? 1 : 0),
            F4(dog.glance.x,dog.glance.y,stride,Float(count)),
            F4(cursor.x,cursor.y,frame.cursor != nil ? frame.cursorOpacity : 0,frame.pulse)
        ]
        camera += dog.paws.map { F4($0,0) }
        camera.append(F4(dog.body,dog.reclining ? 1 : dog.sitting ? 2+dog.rise : 0))
        let ground = frame.ground ?? .zero
        camera.append(F4(ground.x,ground.y,frame.ground != nil ? 1 : 0,0))
        camera.append(F4(Companion.skull,dog.smile))
        let toy=frame.ball
        let radius=TennisBall.radius*(toy?.scale ?? 0)
        let spin=toy?.spin ?? 0
        let marker=toy?.mark ?? .zero
        camera.append(F4(toy?.point ?? .zero,radius))
        let occlusion:Float
        if let toy, dog.jaw>0 {
            occlusion = dog.jaw*(toy.held ? 1:smooth(0.19,0.003,distance(toy.point,dog.mouthPosition(at:.zero))))
        } else { occlusion=0 }
        camera.append(F4(spin,toy?.impact ?? 0,occlusion,dog.jaw))
        camera.append(F4(marker.x,marker.y,toy?.mark != nil ? 1:0,toy?.highlight ?? 0))
        camera.append(F4(frame.cursorOnly,toy?.scale ?? 1,TennisPointer.fill,frame.desktop ? 1 : 0))
        camera.append(F4(axes(dog.heading+dog.yaw,dog.pitch)[0],0))
        let dots=toy?.guide ?? []
        for j in 0..<13 { camera.append(j<dots.count ? F4(dots[j],1) : .zero) }
        guard let cmd = queue.makeCommandBuffer() else { throw DrawingError.encoder }
        func drawPass(_ desc: MTLRenderPassDescriptor) throws -> MTLRenderCommandEncoder {
            guard let enc = cmd.makeRenderCommandEncoder(descriptor:desc) else { throw DrawingError.encoder }
            camera.withUnsafeBytes { bytes in
                enc.setVertexBytes(bytes.baseAddress!,length:bytes.count,index:1)
                enc.setFragmentBytes(bytes.baseAddress!,length:bytes.count,index:1)
            }
            transforms.withUnsafeBytes { enc.setVertexBytes($0.baseAddress!,length:$0.count,index:2) }
            return enc
        }
        func skinMesh(_ enc: MTLRenderCommandEncoder, _ pipeline: MTLRenderPipelineState) {
            enc.setRenderPipelineState(pipeline)
            enc.setDepthStencilState(write)
            enc.setVertexBuffer(shape,offset:0,index:0)
            enc.drawIndexedPrimitives(type:.triangle,indexCount:indexCount,indexType:.uint32,indexBuffer:indices,indexBufferOffset:0)
        }
        let key = MTLRenderPassDescriptor()
        key.depthAttachment.texture = shadow
        key.depthAttachment.clearDepth = 1
        key.depthAttachment.loadAction = .clear
        key.depthAttachment.storeAction = .store
        let sun = try drawPass(key)
        if frame.cursorOnly==0 { skinMesh(sun,depth) }
        sun.endEncoding()

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].resolveTexture = factor>1 ? film : target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = z
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        let draw = try drawPass(pass)
        draw.setRenderPipelineState(stage)
        draw.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        draw.setFragmentTexture(shadow,index:0)
        if frame.cursorOnly==0 { skinMesh(draw,surfaces) }
        if quality >= 0 && frame.cursorOnly==0 {
            draw.setRenderPipelineState(fibers)
            draw.setVertexBuffer(hairs,offset:0,index:0)
            draw.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:2*(count+1),
                                instanceCount:hairCount/Int(stride))
        }
        if toy != nil, let ball {
            draw.setRenderPipelineState(ball)
            draw.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6*56*36)
            if !dots.isEmpty, let guide {
                draw.setRenderPipelineState(guide)
                draw.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6,instanceCount:min(13,dots.count))
            }
        }
        draw.endEncoding()
        if factor>1 {
            let final = MTLRenderPassDescriptor()
            final.colorAttachments[0].texture = target
            final.colorAttachments[0].loadAction = .dontCare
            final.colorAttachments[0].storeAction = .store
            guard let down = cmd.makeRenderCommandEncoder(descriptor:final) else { throw DrawingError.encoder }
            down.setRenderPipelineState(reduce)
            down.setFragmentTexture(film,index:0)
            down.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
            down.endEncoding()
        }
        return cmd
    }

    public func present(_ frame: PortraitFrame, on drawable: CAMetalDrawable,
                        complete: ((Double) -> Void)? = nil) throws {
        guard pending.wait(timeout:.now()) == .success else { return }
        do {
            let command = try encode(frame,drawable.texture,0)
            command.addCompletedHandler { [pending] buffer in
                pending.signal()
                if let complete, buffer.status == .completed {
                    let elapsed = buffer.gpuEndTime-buffer.gpuStartTime
                    DispatchQueue.main.async { complete(elapsed) }
                }
            }
            command.present(drawable)
            command.commit()
        } catch {
            pending.signal()
            throw error
        }
    }

    public func render(_ frame: PortraitFrame, width: Int, height: Int, quality: Int = 1) throws -> Data {
        if output?.width != width || output?.height != height {
            output = try Self.attachment(device,width,height,.bgra8Unorm,1,readable:true)
        }
        guard let output else { throw DrawingError.textureCreation }
        let cmd = try encode(frame,output,quality)
        cmd.commit()
        cmd.waitUntilCompleted()
        if let error = cmd.error { throw error }
        var data = Data(count:width*height*4)
        data.withUnsafeMutableBytes { bytes in
            output.getBytes(bytes.baseAddress!,bytesPerRow:width*4,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
        }
        return data
    }

    /// Premultiplied BGRA, generated from the same relief, seam and felt as
    /// the thrown ball. No per-frame window polling or global cursor mutation.
    public func cursorPixels(side: Int, targeting: Bool) throws -> Data {
        var f=PortraitFrame()
        f.cursorOnly=targeting ? 2:1
        return try render(f,width:side,height:side,quality:2)
    }

    public static func save(_ pixels: Data, width: Int, height: Int, to url: URL) throws {
        try Painter.savePNG(pixels,width:width,height:height,to:url)
    }
}
