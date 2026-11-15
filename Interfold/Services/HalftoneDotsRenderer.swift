import AppKit
import CoreVideo
import Foundation
import Metal
import MetalKit
import simd

/// Metal port of Paper Halftone Dots for live preview + export.
@MainActor
final class HalftoneDotsRenderer {
    static let shared: HalftoneDotsRenderer? = HalftoneDotsRenderer()

    private let metal: EffectMetalHost
    private let pipelineState: MTLRenderPipelineState
    private var previewDestination: MTLTexture?

    private init?() {
        guard let metal = EffectMetalHost.shared else { return nil }
        self.metal = metal

        do {
            let library = try metal.device.makeLibrary(source: HalftoneDotsMetalSource.source, options: nil)
            guard let vertex = library.makeFunction(name: "halftoneDotsVertex"),
                  let fragment = library.makeFunction(name: "halftoneDotsFragment") else {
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

            pipelineState = try metal.device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            return nil
        }
    }

    private func previewDestination(width: Int, height: Int) -> MTLTexture? {
        if let previewDestination,
           previewDestination.width == width,
           previewDestination.height == height {
            return previewDestination
        }
        guard let texture = metal.makeOffscreenTexture(width: width, height: height) else { return nil }
        previewDestination = texture
        return texture
    }

    /// Draw halftone `source` into `destination` (offscreen or drawable texture).
    func encode(
        source: MTLTexture,
        destination: MTLTexture,
        settings: HalftoneDotsSettings,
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

        var uniforms = HalftoneDotsUniforms(
            resolution: SIMD2(Float(destination.width), Float(destination.height)),
            imageAspectRatio: Float(source.width) / max(Float(source.height), 1),
            type: Float(settings.type.rawValue),
            grid: Float(settings.grid.rawValue),
            size: Float(settings.size),
            radius: Float(settings.radius),
            contrast: Float(settings.contrast),
            grainMixer: Float(settings.grainMixer),
            grainOverlay: Float(settings.grainOverlay),
            grainSize: Float(settings.grainSize),
            originalColors: settings.originalColors ? 1 : 0,
            inverted: settings.inverted ? 1 : 0,
            _pad0: 0,
            _pad1: 0,
            _pad2: 0,
            colorFront: settings.colorFront,
            colorBack: settings.colorBack
        )
        encoder.setFragmentBytes(
            &uniforms,
            length: MemoryLayout<HalftoneDotsUniforms>.stride,
            index: 0
        )
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentSamplerState(metal.sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    func render(
        source: MTLTexture,
        destination: MTLTexture,
        settings: HalftoneDotsSettings
    ) {
        guard let commandBuffer = metal.commandQueue.makeCommandBuffer() else { return }
        encode(
            source: source,
            destination: destination,
            settings: settings,
            commandBuffer: commandBuffer
        )
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
    }

    /// Sync path for Save / Replace export (full source resolution).
    func renderToCGImage(
        source: MTLTexture,
        width: Int,
        height: Int,
        settings: HalftoneDotsSettings
    ) -> CGImage? {
        guard let destination = metal.makeOffscreenTexture(width: width, height: height) else { return nil }
        render(source: source, destination: destination, settings: settings)
        return EffectMetalHost.cgImage(from: destination)
    }

    /// Async preview path — no main-thread GPU wait; drops are handled by the caller.
    func renderPreviewAsync(
        source: MTLTexture,
        width: Int,
        height: Int,
        settings: HalftoneDotsSettings,
        completion: @escaping @Sendable (CGImage?) -> Void
    ) {
        let w = max(width, 1)
        let h = max(height, 1)
        guard let destination = previewDestination(width: w, height: h),
              let commandBuffer = metal.commandQueue.makeCommandBuffer() else {
            completion(nil)
            return
        }
        encode(
            source: source,
            destination: destination,
            settings: settings,
            commandBuffer: commandBuffer
        )
        commandBuffer.addCompletedHandler { _ in
            completion(EffectMetalHost.cgImage(from: destination))
        }
        commandBuffer.commit()
    }

    func renderCGImage(
        _ cgImage: CGImage,
        settings: HalftoneDotsSettings
    ) -> CGImage? {
        guard let source = metal.makeTexture(from: cgImage) else { return nil }
        return renderToCGImage(
            source: source,
            width: cgImage.width,
            height: cgImage.height,
            settings: settings
        )
    }

}

/// Matches `HalftoneDotsMetalSource` layout (16-byte aligned float4 fields).
struct HalftoneDotsUniforms {
    var resolution: SIMD2<Float>
    var imageAspectRatio: Float
    var type: Float
    var grid: Float
    var size: Float
    var radius: Float
    var contrast: Float
    var grainMixer: Float
    var grainOverlay: Float
    var grainSize: Float
    var originalColors: Float
    var inverted: Float
    var _pad0: Float = 0
    var _pad1: Float = 0
    var _pad2: Float = 0
    var colorFront: SIMD4<Float>
    var colorBack: SIMD4<Float>
}
