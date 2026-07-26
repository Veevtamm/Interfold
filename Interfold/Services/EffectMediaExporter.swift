import AppKit
import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Burns an effect into a new file or replaces the source.
@MainActor
enum EffectMediaExporter {
    enum Mode {
        case saveAsNew
        case replace
    }

    enum Effect {
        case dithering(ImageDitheringSettings)
        case halftone(HalftoneDotsSettings)

        var fileSuffix: String {
            switch self {
            case .dithering: return "-dithered"
            case .halftone: return "-halftone"
            }
        }
    }

    enum ExportError: Error {
        case rendererUnavailable
        case loadFailed
        case writeFailed
        case unsupported
    }

    static func export(
        item: MediaItem,
        effect: Effect,
        mode: Mode
    ) async throws -> URL {
        let destination: URL
        switch mode {
        case .saveAsNew:
            destination = uniqueDestination(for: item.url, suffix: effect.fileSuffix)
        case .replace:
            destination = item.url
        }

        switch item.kind {
        case .image:
            try exportStillImage(from: item.url, to: destination, effect: effect)
        case .gif:
            try exportGIF(from: item.url, to: destination, effect: effect)
        case .video:
            try await exportVideo(from: item.url, to: destination, effect: effect)
        }

        return destination
    }

    // MARK: - Image

    private static func exportStillImage(
        from sourceURL: URL,
        to destinationURL: URL,
        effect: Effect
    ) throws {
        guard let sourceImage = NSImage(contentsOf: sourceURL),
              let cg = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let rendered = renderCGImage(cg, effect: effect) else {
            throw ExportError.loadFailed
        }
        try writeStillImage(rendered, from: sourceURL, to: destinationURL)
    }

    private static func writeStillImage(
        _ rendered: CGImage,
        from sourceURL: URL,
        to destinationURL: URL
    ) throws {
        let ext = sourceURL.pathExtension.lowercased()
        let data: Data?
        switch ext {
        case "jpg", "jpeg":
            data = jpegData(from: rendered)
        case "png", "webp", "bmp", "tif", "tiff", "heic", "heif":
            data = pngData(from: rendered)
        default:
            data = pngData(from: rendered)
        }
        guard let data else { throw ExportError.writeFailed }

        if destinationURL == sourceURL {
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(destinationURL.pathExtension.isEmpty ? "png" : destinationURL.pathExtension)
            try data.write(to: temp, options: .atomic)
            _ = try FileManager.default.replaceItemAt(destinationURL, withItemAt: temp)
        } else {
            let final = destinationURL.deletingPathExtension()
                .appendingPathExtension(ext == "jpg" || ext == "jpeg" ? "jpg" : "png")
            try data.write(to: final, options: .atomic)
        }
    }

    // MARK: - GIF

    private static func exportGIF(
        from sourceURL: URL,
        to destinationURL: URL,
        effect: Effect
    ) throws {
        try exportGIF(from: sourceURL, to: destinationURL) { frame in
            renderCGImage(frame, effect: effect)
        }
    }

    private static func exportGIF(
        from sourceURL: URL,
        to destinationURL: URL,
        renderFrame: (CGImage) -> CGImage?
    ) throws {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
            throw ExportError.loadFailed
        }

        let count = CGImageSourceGetCount(source)
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("gif")

        guard let dest = CGImageDestinationCreateWithURL(
            temp as CFURL,
            UTType.gif.identifier as CFString,
            count,
            nil
        ) else {
            throw ExportError.writeFailed
        }

        for index in 0..<count {
            guard let frame = CGImageSourceCreateImageAtIndex(source, index, nil),
                  let rendered = renderFrame(frame) else {
                throw ExportError.loadFailed
            }
            let delay = gifDelay(source: source, index: index)
            let frameProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: delay,
                ],
            ]
            CGImageDestinationAddImage(dest, rendered, frameProps as CFDictionary)
        }

        guard CGImageDestinationFinalize(dest) else {
            throw ExportError.writeFailed
        }

        if destinationURL == sourceURL {
            _ = try FileManager.default.replaceItemAt(destinationURL, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: destinationURL)
        }
    }

    // MARK: - Video

    private static func exportVideo(
        from sourceURL: URL,
        to destinationURL: URL,
        effect: Effect
    ) async throws {
        try await exportVideo(from: sourceURL, to: destinationURL) { pixelBuffer, width, height in
            renderVideoFrame(pixelBuffer, width: width, height: height, effect: effect)
        }
    }

    private static func exportVideo(
        from sourceURL: URL,
        to destinationURL: URL,
        renderFrame: @escaping (CVPixelBuffer, Int, Int) -> CGImage?
    ) async throws {
        let asset = AVURLAsset(url: sourceURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.loadFailed
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let size = naturalSize.applying(transform)
        let width = Int(abs(size.width))
        let height = Int(abs(size.height))
        let frameRate = try await videoTrack.load(.nominalFrameRate)
        let duration = try await asset.load(.duration)

        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")

        guard let writer = try? AVAssetWriter(outputURL: temp, fileType: .mp4) else {
            throw ExportError.writeFailed
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ]
        )
        writer.add(writerInput)

        var audioInput: AVAssetWriterInput?
        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first {
            let audioSettings = try await audioTrack.load(.formatDescriptions).first
                .flatMap { _ in
                    [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVSampleRateKey: 44_100,
                        AVNumberOfChannelsKey: 2,
                        AVEncoderBitRateKey: 128_000,
                    ] as [String: Any]
                }
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioInput = input
            }
        }

        guard writer.startWriting() else { throw ExportError.writeFailed }
        writer.startSession(atSourceTime: .zero)

        let reader = try AVAssetReader(asset: asset)
        let videoOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            ]
        )
        videoOutput.alwaysCopiesSampleData = false
        reader.add(videoOutput)

        var audioOutput: AVAssetReaderTrackOutput?
        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first {
            let out = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
            ])
            out.alwaysCopiesSampleData = false
            if reader.canAdd(out) {
                reader.add(out)
                audioOutput = out
            }
        }

        guard reader.startReading() else { throw ExportError.loadFailed }

        var frameIndex: Int64 = 0
        let frameDuration = CMTime(
            value: 1,
            timescale: CMTimeScale(max(frameRate, 1).rounded())
        )

        while reader.status == .reading {
            if writerInput.isReadyForMoreMediaData,
               let sample = videoOutput.copyNextSampleBuffer(),
               let pixelBuffer = CMSampleBufferGetImageBuffer(sample),
               let rendered = renderFrame(pixelBuffer, width, height),
               let outBuffer = makePixelBuffer(from: rendered, width: width, height: height)
            {
                let pts = CMTimeMultiply(frameDuration, multiplier: Int32(frameIndex))
                adaptor.append(outBuffer, withPresentationTime: pts)
                frameIndex += 1
            } else if !writerInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            } else {
                break
            }

            if let audioInput, let audioOutput, audioInput.isReadyForMoreMediaData,
               let audioSample = audioOutput.copyNextSampleBuffer() {
                audioInput.append(audioSample)
            }

            if CMTimeCompare(CMTimeMultiply(frameDuration, multiplier: Int32(frameIndex)), duration) >= 0 {
                break
            }
        }

        writerInput.markAsFinished()
        audioInput?.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw ExportError.writeFailed }

        if destinationURL == sourceURL {
            _ = try FileManager.default.replaceItemAt(destinationURL, withItemAt: temp)
        } else {
            let final = destinationURL.deletingPathExtension().appendingPathExtension("mp4")
            if FileManager.default.fileExists(atPath: final.path) {
                try FileManager.default.removeItem(at: final)
            }
            try FileManager.default.moveItem(at: temp, to: final)
        }
    }

    // MARK: - Effect render

    private static func renderCGImage(_ image: CGImage, effect: Effect) -> CGImage? {
        switch effect {
        case .dithering(let settings):
            guard let renderer = ImageDitheringRenderer.shared else { return nil }
            return renderer.renderCGImage(image, settings: settings)
        case .halftone(let settings):
            guard let renderer = HalftoneDotsRenderer.shared else { return nil }
            return renderer.renderCGImage(image, settings: settings)
        }
    }

    private static func renderVideoFrame(
        _ pixelBuffer: CVPixelBuffer,
        width: Int,
        height: Int,
        effect: Effect
    ) -> CGImage? {
        switch effect {
        case .dithering(let settings):
            guard let renderer = ImageDitheringRenderer.shared,
                  let texture = renderer.makeTexture(from: pixelBuffer) else { return nil }
            return renderer.renderToCGImage(
                source: texture,
                width: width,
                height: height,
                settings: settings,
                pixelRatio: 1
            )
        case .halftone(let settings):
            guard let renderer = HalftoneDotsRenderer.shared,
                  let texture = renderer.makeTexture(from: pixelBuffer) else { return nil }
            return renderer.renderToCGImage(
                source: texture,
                width: width,
                height: height,
                settings: settings
            )
        }
    }

    // MARK: - Helpers

    static func uniqueDestination(for sourceURL: URL, suffix: String) -> URL {
        let folder = sourceURL.deletingLastPathComponent()
        let base = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension
        var candidate = folder.appendingPathComponent("\(base)\(suffix)").appendingPathExtension(ext)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder
                .appendingPathComponent("\(base)\(suffix)-\(index)")
                .appendingPathExtension(ext)
            index += 1
        }
        return candidate
    }

    private static func pngData(from image: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .png, properties: [:])
    }

    private static func jpegData(from image: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])
    }

    private static func gifDelay(source: CGImageSource, index: Int) -> Double {
        let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let unclamped = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif?[kCGImagePropertyGIFDelayTime] as? Double
        return max(unclamped ?? clamped ?? 0.1, 0.02)
    }

    private static func makePixelBuffer(
        from image: CGImage,
        width: Int,
        height: Int
    ) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferMetalCompatibilityKey: true,
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &buffer
        )
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
