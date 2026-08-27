import AppKit
import AVFoundation
import CoreVideo
import ImageIO
import Metal
import SwiftUI

enum EffectMediaSource: Equatable {
    case image(URL)
    case gif(URL)
    case video(URL)
}

enum EffectLivePreview: Equatable {
    case dithering(ImageDitheringSettings)
    case halftone(HalftoneDotsSettings)
}

/// Live effect preview at display resolution (async Metal) — GIF/video no longer
/// block the main thread with full-source sync readback each frame.
struct EffectProcessedMediaView: NSViewRepresentable {
    let source: EffectMediaSource
    var effect: EffectLivePreview

    func makeNSView(context: Context) -> EffectProcessedMediaNSView {
        let view = EffectProcessedMediaNSView()
        view.apply(source: source, effect: effect)
        return view
    }

    func updateNSView(_ nsView: EffectProcessedMediaNSView, context: Context) {
        nsView.apply(source: source, effect: effect)
    }

    static func dismantleNSView(_ nsView: EffectProcessedMediaNSView, coordinator: ()) {
        nsView.tearDown()
    }
}

final class EffectProcessedMediaNSView: NSView {
    private let imageView = NSImageView()
    private var effect: EffectLivePreview = .dithering(.default)
    private var currentSource: EffectMediaSource?
    private var sourceTexture: MTLTexture?

    // Preview scheduling
    private var isRenderInFlight = false
    private var pendingRedraw = false
    private var renderGeneration: UInt64 = 0
    /// Keeps the current video CVPixelBuffer alive while its Metal wrap is in flight.
    private var retainedVideoBuffer: CVPixelBuffer?

    // GIF
    private var gifFrames: [MTLTexture] = []
    private var gifDelays: [Double] = []
    private var gifIndex = 0
    private var gifTimer: Timer?

    // Video
    private var player: AVPlayer?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var displayLink: CVDisplayLink?
    private var endObserver: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.animates = false
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(imageView)
    }

    override var isOpaque: Bool { false }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let sizeChanged = imageView.frame.size != bounds.size
        imageView.frame = bounds
        if sizeChanged, sourceTexture != nil {
            requestRedraw()
        }
    }

    func apply(source: EffectMediaSource, effect: EffectLivePreview) {
        let clamped = Self.clamped(effect)
        let sourceChanged = currentSource != source
        let effectChanged = self.effect != clamped
        self.effect = clamped
        if sourceChanged {
            tearDownMedia()
            currentSource = source
            load(source: source)
        } else if effectChanged {
            requestRedraw()
        }
    }

    func tearDown() {
        tearDownMedia()
    }

    private static func clamped(_ effect: EffectLivePreview) -> EffectLivePreview {
        switch effect {
        case .dithering(var settings):
            settings.size = min(
                ImageDitheringSettings.sizeRange.upperBound,
                max(ImageDitheringSettings.sizeRange.lowerBound, settings.size)
            )
            return .dithering(settings)
        case .halftone(var settings):
            settings.size = min(
                HalftoneDotsSettings.sizeRange.upperBound,
                max(HalftoneDotsSettings.sizeRange.lowerBound, settings.size)
            )
            settings.radius = min(
                HalftoneDotsSettings.radiusRange.upperBound,
                max(HalftoneDotsSettings.radiusRange.lowerBound, settings.radius)
            )
            settings.contrast = min(
                HalftoneDotsSettings.unitRange.upperBound,
                max(HalftoneDotsSettings.unitRange.lowerBound, settings.contrast)
            )
            settings.grainMixer = min(
                HalftoneDotsSettings.unitRange.upperBound,
                max(HalftoneDotsSettings.unitRange.lowerBound, settings.grainMixer)
            )
            settings.grainOverlay = min(
                HalftoneDotsSettings.unitRange.upperBound,
                max(HalftoneDotsSettings.unitRange.lowerBound, settings.grainOverlay)
            )
            settings.grainSize = min(
                HalftoneDotsSettings.unitRange.upperBound,
                max(HalftoneDotsSettings.unitRange.lowerBound, settings.grainSize)
            )
            return .halftone(settings)
        }
    }

    private func tearDownMedia() {
        renderGeneration &+= 1
        pendingRedraw = false
        isRenderInFlight = false
        gifTimer?.invalidate()
        gifTimer = nil
        gifFrames = []
        gifDelays = []
        gifIndex = 0
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        stopDisplayLink()
        if let player {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        player = nil
        videoOutput = nil
        retainedVideoBuffer = nil
        sourceTexture = nil
        // Keep last frame visible during SwiftUI teardown so toggle-off
        // doesn't flash empty before the underlay media reappears.
    }

    private func load(source: EffectMediaSource) {
        switch source {
        case .image(let url):
            if let image = NSImage(contentsOf: url) {
                // Instant unprocessed stand-in until Metal preview arrives.
                imageView.image = image
                sourceTexture = makeTexture(from: image)
            }
            requestRedraw()

        case .gif(let url):
            loadGIF(url: url)

        case .video(let url):
            loadVideo(url: url)
        }
    }

    private func requestRedraw() {
        if isRenderInFlight {
            pendingRedraw = true
            return
        }
        redrawAsync()
    }

    private func redrawAsync() {
        guard let sourceTexture else {
            imageView.image = nil
            return
        }

        let fit = fittedImageSize(
            imageWidth: CGFloat(sourceTexture.width),
            imageHeight: CGFloat(sourceTexture.height),
            in: bounds.size
        )
        guard fit.width > 1, fit.height > 1 else {
            // Layout not ready yet — retry when bounds arrive (`layout`).
            return
        }

        let scale = window?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor
            ?? 2
        let rawW = max(1, Int((fit.width * scale).rounded()))
        let rawH = max(1, Int((fit.height * scale).rounded()))

        isRenderInFlight = true
        let generation = renderGeneration
        let source = sourceTexture
        let videoHold = retainedVideoBuffer

        switch effect {
        case .dithering(let settings):
            guard let renderer = ImageDitheringRenderer.shared else {
                isRenderInFlight = false
                imageView.image = nil
                return
            }
            let (width, height) = ImageDitheringRenderer.cappedPreviewSize(width: rawW, height: rawH)
            // Screen-space Size → destination pixels (display-res preview).
            var previewSettings = settings
            previewSettings.size = settings.size * Double(width) / Double(fit.width)
            renderer.renderPreviewAsync(
                source: source,
                width: width,
                height: height,
                settings: previewSettings,
                pixelRatio: 1
            ) { [weak self] cgImage in
                DispatchQueue.main.async {
                    self?.handlePreviewResult(cgImage, generation: generation, videoHold: videoHold)
                }
            }

        case .halftone(let settings):
            guard let renderer = HalftoneDotsRenderer.shared else {
                isRenderInFlight = false
                imageView.image = nil
                return
            }
            let (width, height) = HalftoneDotsRenderer.cappedPreviewSize(width: rawW, height: rawH)
            renderer.renderPreviewAsync(
                source: source,
                width: width,
                height: height,
                settings: settings
            ) { [weak self] cgImage in
                DispatchQueue.main.async {
                    self?.handlePreviewResult(cgImage, generation: generation, videoHold: videoHold)
                }
            }
        }
    }

    private func handlePreviewResult(
        _ cgImage: CGImage?,
        generation: UInt64,
        videoHold: CVPixelBuffer?
    ) {
        _ = videoHold
        guard generation == renderGeneration else {
            isRenderInFlight = false
            finishRenderCycle()
            return
        }
        isRenderInFlight = false
        if let cgImage {
            imageView.image = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
        }
        finishRenderCycle()
    }

    /// After an effect pass: pull a fresh video frame, or flush a pending GIF/settings redraw.
    private func finishRenderCycle() {
        if case .video = currentSource {
            pendingRedraw = false
            pullVideoFrame()
            return
        }
        if pendingRedraw {
            pendingRedraw = false
            requestRedraw()
        }
    }

    private func fittedImageSize(
        imageWidth: CGFloat,
        imageHeight: CGFloat,
        in container: CGSize
    ) -> CGSize {
        guard imageWidth > 0, imageHeight > 0,
              container.width > 0, container.height > 0 else {
            return container
        }
        let imageAspect = imageWidth / imageHeight
        let containerAspect = container.width / container.height
        if containerAspect > imageAspect {
            let height = container.height
            return CGSize(width: height * imageAspect, height: height)
        }
        let width = container.width
        return CGSize(width: width, height: width / imageAspect)
    }

    private func loadGIF(url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return }
        let count = CGImageSourceGetCount(source)
        var frames: [MTLTexture] = []
        var delays: [Double] = []
        var firstImage: NSImage?
        for i in 0..<count {
            guard let cg = CGImageSourceCreateImageAtIndex(source, i, nil),
                  let texture = makeTexture(from: cg) else { continue }
            if firstImage == nil {
                firstImage = NSImage(
                    cgImage: cg,
                    size: NSSize(width: cg.width, height: cg.height)
                )
            }
            frames.append(texture)
            delays.append(Self.gifDelay(source: source, index: i))
        }
        gifFrames = frames
        gifDelays = delays
        gifIndex = 0
        sourceTexture = frames.first
        if let firstImage {
            imageView.image = firstImage
        }
        requestRedraw()
        scheduleNextGIFFrame()
    }

    private func scheduleNextGIFFrame() {
        gifTimer?.invalidate()
        guard gifFrames.count > 1 else { return }
        let delay = gifDelays.indices.contains(gifIndex) ? gifDelays[gifIndex] : 0.1
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.gifIndex = (self.gifIndex + 1) % self.gifFrames.count
            self.sourceTexture = self.gifFrames[self.gifIndex]
            self.requestRedraw()
            self.scheduleNextGIFFrame()
        }
        // `.common` so GIF keeps ticking while chrome / sliders are tracking.
        RunLoop.main.add(timer, forMode: .common)
        gifTimer = timer
    }

    private func loadVideo(url: URL) {
        let item = AVPlayerItem(url: url)
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
        item.add(output)
        videoOutput = output

        let player = AVPlayer(playerItem: item)
        player.isMuted = false
        self.player = player
        player.play()

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.player?.seek(to: .zero)
            self?.player?.play()
        }

        startDisplayLink()
    }

    private func startDisplayLink() {
        stopDisplayLink()
        var link: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&link)
        guard let link else { return }
        displayLink = link
        let callback: CVDisplayLinkOutputCallback = { _, _, _, _, _, context in
            guard let context else { return kCVReturnSuccess }
            let view = Unmanaged<EffectProcessedMediaNSView>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async {
                view.pullVideoFrame()
            }
            return kCVReturnSuccess
        }
        CVDisplayLinkSetOutputCallback(
            link,
            callback,
            Unmanaged.passUnretained(self).toOpaque()
        )
        CVDisplayLinkStart(link)
    }

    private func stopDisplayLink() {
        if let displayLink {
            CVDisplayLinkStop(displayLink)
            self.displayLink = nil
        }
    }

    private func pullVideoFrame() {
        guard let output = videoOutput,
              let player,
              let item = player.currentItem else { return }
        let time = item.currentTime()
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil),
              let texture = makeTexture(from: buffer) else {
            return
        }
        // Always keep the latest frame — even if an effect pass is in flight.
        retainedVideoBuffer = buffer
        sourceTexture = texture
        requestRedraw()
    }

    private func makeTexture(from image: NSImage) -> MTLTexture? {
        switch effect {
        case .dithering:
            return ImageDitheringRenderer.shared?.makeTexture(from: image)
        case .halftone:
            return HalftoneDotsRenderer.shared?.makeTexture(from: image)
        }
    }

    private func makeTexture(from cgImage: CGImage) -> MTLTexture? {
        switch effect {
        case .dithering:
            return ImageDitheringRenderer.shared?.makeTexture(from: cgImage)
        case .halftone:
            return HalftoneDotsRenderer.shared?.makeTexture(from: cgImage)
        }
    }

    private func makeTexture(from pixelBuffer: CVPixelBuffer) -> MTLTexture? {
        switch effect {
        case .dithering:
            return ImageDitheringRenderer.shared?.makeTexture(from: pixelBuffer)
        case .halftone:
            return HalftoneDotsRenderer.shared?.makeTexture(from: pixelBuffer)
        }
    }

    private static func gifDelay(source: CGImageSource, index: Int) -> Double {
        let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let unclamped = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif?[kCGImagePropertyGIFDelayTime] as? Double
        return max(unclamped ?? clamped ?? 0.1, 0.02)
    }
}
