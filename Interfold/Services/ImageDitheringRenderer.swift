import AppKit
import CoreVideo
import Foundation
import Metal
import MetalKit
import simd

/// Metal port of Paper Image Dithering for live preview + export.
@MainActor
final class ImageDitheringRenderer {
    static let shared: ImageDitheringRenderer? = ImageDitheringRenderer()

    /// Soft cap for live preview destination (long edge, backing pixels).
    nonisolated static let previewMaxEdge: Int = 1920

    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let textureLoader: MTKTextureLoader
    private var textureCache: CVMetalTextureCache?
    private var previewDestination: MTLTexture?

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return nil
        }
        self.device = device
        self.commandQueue = queue
        self.textureLoader = MTKTextureLoader(device: device)
        CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)

        do {
            let library = try device.makeLibrary(source: ImageDitheringMetalSource.source, options: nil)
            guard let vertex = library.makeFunction(name: "imageDitheringVertex"),
                  let fragment = library.makeFunction(name: "imageDitheringFragment") else {
                return nil
            }

            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            descriptor.colorAttachments[0].isBlendingEnabled = true
            descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
            descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

            pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            return nil
        }

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            return nil
        }
        self.sampler = sampler
    }

    func makeTexture(from cgImage: CGImage) -> MTLTexture? {
        try? textureLoader.newTexture(
            cgImage: cgImage,
            options: [
                .SRGB: false,
                .origin: MTKTextureLoader.Origin.topLeft,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            ]
        )
    }

    func makeTexture(from nsImage: NSImage) -> MTLTexture? {
        guard let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        return makeTexture(from: cgImage)
    }

    /// Zero-copy wrap of a pixel buffer (valid only while the buffer is retained).
    func makeTexture(from pixelBuffer: CVPixelBuffer) -> MTLTexture? {
        guard let textureCache else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            nil,
            textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            width,
            height,
            0,
            &cvTexture
        )
        guard status == kCVReturnSuccess,
              let cvTexture,
              let texture = CVMetalTextureGetTexture(cvTexture) else {
            return nil
        }
        return texture
    }

    func makeOffscreenTexture(width: Int, height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: max(width, 1),
            height: max(height, 1),
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        return device.makeTexture(descriptor: descriptor)
    }

    private func previewDestination(width: Int, height: Int) -> MTLTexture? {
        if let previewDestination,
           previewDestination.width == width,
           previewDestination.height == height {
            return previewDestination
        }
        guard let texture = makeOffscreenTexture(width: width, height: height) else { return nil }
        previewDestination = texture
        return texture
    }

    /// Draw dithered `source` into `destination` (offscreen or drawable texture).
    func encode(
        source: MTLTexture,
        destination: MTLTexture,
        settings: ImageDitheringSettings,
        pixelRatio: Float,
        commandBuffer: MTLCommandBuffer,
        clearToTransparent: Bool = true
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = destination
        pass.colorAttachments[0].loadAction = clearToTransparent ? .clear : .dontCare
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipelineState)

        var uniforms = ImageDitheringUniforms(
            resolution: SIMD2(Float(destination.width), Float(destination.height)),
            pixelRatio: pixelRatio,
            imageAspectRatio: Float(source.width) / max(Float(source.height), 1),
            type: Float(settings.type.rawValue),
            pxSize: Float(settings.size),
            colorSteps: Float(settings.colorSteps),
            originalColors: settings.originalColors ? 1 : 0,
            inverted: settings.inverted ? 1 : 0,
            _pad0: 0,
            colorFront: settings.colorFront,
            colorBack: settings.colorBack,
            colorHighlight: settings.colorHighlight
        )
        encoder.setFragmentBytes(
            &uniforms,
            length: MemoryLayout<ImageDitheringUniforms>.stride,
            index: 0
        )
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    func render(
        source: MTLTexture,
        destination: MTLTexture,
        settings: ImageDitheringSettings,
        pixelRatio: Float = 1
    ) {
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        encode(
            source: source,
            destination: destination,
            settings: settings,
            pixelRatio: pixelRatio,
            commandBuffer: commandBuffer
        )
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
    }

    /// Live preview into MTKView drawable.
    func draw(
        source: MTLTexture,
        view: MTKView,
        settings: ImageDitheringSettings
    ) {
        guard let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let pixelRatio = Float(
            view.window?.backingScaleFactor
                ?? NSScreen.main?.backingScaleFactor
                ?? 2
        )
        encode(
            source: source,
            destination: drawable.texture,
            settings: settings,
            pixelRatio: pixelRatio,
            commandBuffer: commandBuffer
        )
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Sync path for Save / Replace export (full source resolution).
    func renderToCGImage(
        source: MTLTexture,
        width: Int,
        height: Int,
        settings: ImageDitheringSettings,
        pixelRatio: Float = 1
    ) -> CGImage? {
        guard let destination = makeOffscreenTexture(width: width, height: height) else { return nil }
        render(source: source, destination: destination, settings: settings, pixelRatio: pixelRatio)
        return Self.cgImage(from: destination)
    }

    /// Async preview path — no main-thread GPU wait; drops are handled by the caller.
    func renderPreviewAsync(
        source: MTLTexture,
        width: Int,
        height: Int,
        settings: ImageDitheringSettings,
        pixelRatio: Float = 1,
        completion: @escaping @Sendable (CGImage?) -> Void
    ) {
        let w = max(width, 1)
        let h = max(height, 1)
        guard let destination = previewDestination(width: w, height: h),
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            completion(nil)
            return
        }
        encode(
            source: source,
            destination: destination,
            settings: settings,
            pixelRatio: pixelRatio,
            commandBuffer: commandBuffer
        )
        commandBuffer.addCompletedHandler { _ in
            completion(Self.cgImage(from: destination))
        }
        commandBuffer.commit()
    }

    func renderCGImage(
        _ cgImage: CGImage,
        settings: ImageDitheringSettings
    ) -> CGImage? {
        guard let source = makeTexture(from: cgImage) else { return nil }
        return renderToCGImage(
            source: source,
            width: cgImage.width,
            height: cgImage.height,
            settings: settings,
            pixelRatio: 1
        )
    }

    static func cappedPreviewSize(width: Int, height: Int, maxEdge: Int = previewMaxEdge) -> (Int, Int) {
        let w = max(width, 1)
        let h = max(height, 1)
        let edge = max(w, h)
        guard edge > maxEdge else { return (w, h) }
        let scale = CGFloat(maxEdge) / CGFloat(edge)
        return (
            max(1, Int((CGFloat(w) * scale).rounded())),
            max(1, Int((CGFloat(h) * scale).rounded()))
        )
    }

    private static func cgImage(from texture: MTLTexture) -> CGImage? {
        let width = texture.width
        let height = texture.height
        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        texture.getBytes(
            &bytes,
            bytesPerRow: bytesPerRow,
            from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0
        )
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let b = bytes[i]
            bytes[i] = bytes[i + 2]
            bytes[i + 2] = b
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        return context.makeImage()
    }
}

/// Matches `ImageDithering.metal` layout (16-byte aligned float4 fields).
struct ImageDitheringUniforms {
    var resolution: SIMD2<Float>
    var pixelRatio: Float
    var imageAspectRatio: Float
    var type: Float
    var pxSize: Float
    var colorSteps: Float
    var originalColors: Float
    var inverted: Float
    var _pad0: Float = 0
    var colorFront: SIMD4<Float>
    var colorBack: SIMD4<Float>
    var colorHighlight: SIMD4<Float>
}
