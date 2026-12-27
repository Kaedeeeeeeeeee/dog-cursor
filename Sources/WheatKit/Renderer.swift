import Foundation
import Metal
import QuartzCore
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public enum DrawingError: Error {
    case metalUnavailable, missingShader, pipelineCreation, textureCreation, encoder, png
}

public final class Painter {
    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let edgePipeline: MTLRenderPipelineState
    private var nativeBuffer: MTLTexture?
    private let inFlight = DispatchSemaphore(value: 2)
    private var buffer: MTLTexture?
    public init() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { throw DrawingError.metalUnavailable }
        self.device = device
        self.queue = queue
        guard let url = Bundle.module.url(forResource: "Corgi", withExtension: "metal")
        else { throw DrawingError.missingShader }
        let source = try String(contentsOf: url, encoding: .utf8)
        let library = try device.makeLibrary(source: source, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.label = "Wheat · studio"
        guard let vertex = library.makeFunction(name: "studioQuad"),
              let dog = library.makeFunction(name: "stage"),
              let edges = library.makeFunction(name: "edgeResolve") else { throw DrawingError.pipelineCreation }
        desc.vertexFunction = vertex
        desc.fragmentFunction = dog
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: desc)
        desc.label = "Wheat · smooth display edges"
        desc.fragmentFunction = edges
        edgePipeline = try device.makeRenderPipelineState(descriptor: desc)
    }

    private func encode(_ shot: Shot, quality: Int, into texture: MTLTexture) throws -> MTLCommandBuffer {
        let pass = MTLRenderPassDescriptor()
        if quality==0 && (nativeBuffer?.width != texture.width || nativeBuffer?.height != texture.height) {
            let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:texture.width,
                                                               height:texture.height,mipmapped:false)
            desc.storageMode = .private
            desc.usage = [.shaderRead,.renderTarget]
            nativeBuffer=device.makeTexture(descriptor:desc)
        }
        let edgeInput: MTLTexture? = quality==0 ? nativeBuffer : nil
        pass.colorAttachments[0].texture = edgeInput ?? texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { throw DrawingError.encoder }
        enc.setRenderPipelineState(pipeline)
        let u = shot.uniforms(width: texture.width,height: texture.height,quality: quality)
        u.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
        enc.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3)
        enc.endEncoding()
        if let edgeInput {
            pass.colorAttachments[0].texture=texture
            guard let aa=cmd.makeRenderCommandEncoder(descriptor:pass) else { throw DrawingError.encoder }
            aa.setRenderPipelineState(edgePipeline)
            aa.setFragmentTexture(edgeInput,index:0)
            aa.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
            aa.endEncoding()
        }
        return cmd
    }

    public func present(_ shot: Shot, on drawable: CAMetalDrawable, quality: Int = 1,
                        completed: ((Double)->Void)? = nil) throws {
        guard inFlight.wait(timeout: .now()) == .success else { return }
        do {
            let cmd = try encode(shot,quality: quality,into: drawable.texture)
            cmd.addCompletedHandler { [inFlight] command in
                inFlight.signal()
                if let completed, command.status == .completed {
                    let duration = command.gpuEndTime-command.gpuStartTime
                    DispatchQueue.main.async { completed(duration) }
                }
            }
            cmd.present(drawable)
            cmd.commit()
        } catch {
            inFlight.signal()
            throw error
        }
    }

    /// Offline readback of the very same fragment function as the live view.
    public func render(_ shot: Shot, width: Int, height: Int, quality: Int = 2) throws -> Data {
        if buffer?.width != width || buffer?.height != height {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                 height: height, mipmapped: false)
            desc.storageMode = .shared
            desc.usage = [.renderTarget]
            buffer = device.makeTexture(descriptor: desc)
        }
        guard let buffer else { throw DrawingError.textureCreation }
        let cmd = try encode(shot,quality: quality,into: buffer)
        cmd.commit()
        cmd.waitUntilCompleted()
        if let error = cmd.error { throw error }
        var data = Data(count:width*height*4)
        data.withUnsafeMutableBytes {
            buffer.getBytes($0.baseAddress!, bytesPerRow: width*4, from: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0)
        }
        return data
    }

    public static func savePNG(_ data: Data, width: Int, height: Int, to url: URL) throws {
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: width,height: height,bitsPerComponent: 8,bitsPerPixel: 32,
                                  bytesPerRow: width*4,space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: info),provider: provider,decode:nil,
                                  shouldInterpolate:false,intent:.defaultIntent),
              let dst = CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil) else {
            throw DrawingError.png
        }
        CGImageDestinationAddImage(dst,image,nil)
        guard CGImageDestinationFinalize(dst) else { throw DrawingError.png }
    }
}
