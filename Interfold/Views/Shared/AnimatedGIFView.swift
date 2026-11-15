import AppKit
import ImageIO
import SwiftUI

/// Shared GIF frame delay. Gallery skips a non-positive unclamped value and floors later.
/// Effect preview and export coalesce and floor at 0.02. Those timings stay different on purpose.
enum GIFFrameTiming {
    static func galleryDelay(source: CGImageSource, index: Int) -> Double {
        let fallback = 0.1
        guard
            let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
            let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        else { return fallback }

        if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0 {
            return unclamped
        }
        if let delay = gif[kCGImagePropertyGIFDelayTime] as? Double, delay > 0 {
            return delay
        }
        return fallback
    }

    static func effectDelay(source: CGImageSource, index: Int) -> Double {
        let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let unclamped = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif?[kCGImagePropertyGIFDelayTime] as? Double
        return max(unclamped ?? clamped ?? 0.1, 0.02)
    }
}

/// Decoded GIF frames. Decode runs off the main thread; `NSImage` is built on main.
enum GIFFrameStore {
    private final class Box: NSObject {
        let frames: [NSImage]
        let delays: [Double]
        init(frames: [NSImage], delays: [Double]) {
            self.frames = frames
            self.delays = delays
        }
    }

    private static let cache = NSCache<NSString, Box>()
    private static let queue = DispatchQueue(label: "interfold.gif-decode", qos: .userInitiated)

    static func load(
        url: URL?,
        data: Data?,
        maxPixel: Int?,
        completion: @escaping (_ frames: [NSImage], _ delays: [Double]) -> Void
    ) {
        let key = cacheKey(url: url, data: data, maxPixel: maxPixel)
        if let cached = cache.object(forKey: key) {
            DispatchQueue.main.async { completion(cached.frames, cached.delays) }
            return
        }
        queue.async {
            let decoded = decode(url: url, data: data, maxPixel: maxPixel)
            DispatchQueue.main.async {
                let frames = decoded.images.map {
                    NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height))
                }
                let box = Box(frames: frames, delays: decoded.delays)
                if !frames.isEmpty {
                    cache.setObject(box, forKey: key)
                }
                completion(frames, decoded.delays)
            }
        }
    }

    private static func cacheKey(url: URL?, data: Data?, maxPixel: Int?) -> NSString {
        let pixel = maxPixel.map(String.init) ?? "full"
        if let url {
            return "\(url.path)|\(pixel)" as NSString
        }
        return "data:\(data?.hashValue ?? 0)|\(pixel)" as NSString
    }

    private static func decode(url: URL?, data: Data?, maxPixel: Int?) -> (images: [CGImage], delays: [Double]) {
        let source: CGImageSource?
        if let data {
            source = CGImageSourceCreateWithData(data as CFData, nil)
        } else if let url {
            source = CGImageSourceCreateWithURL(url as CFURL, nil)
        } else {
            source = nil
        }
        guard let source else { return ([], []) }
        let count = CGImageSourceGetCount(source)
        var images: [CGImage] = []
        var delays: [Double] = []
        images.reserveCapacity(count)
        let options = thumbnailOptions(maxPixel: maxPixel)
        for index in 0..<count {
            let image: CGImage?
            if let options {
                image = CGImageSourceCreateThumbnailAtIndex(source, index, options)
            } else {
                image = CGImageSourceCreateImageAtIndex(source, index, nil)
            }
            guard let image else { continue }
            images.append(image)
            delays.append(GIFFrameTiming.galleryDelay(source: source, index: index))
        }
        return (images, delays)
    }

    private static func thumbnailOptions(maxPixel: Int?) -> CFDictionary? {
        guard let maxPixel else { return nil }
        return [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary
    }
}

/// Animated GIF without controls; pauses when `isPlaying` is false.
/// `maxPixel` caps gallery and import previews. Viewer passes nil so original size stays sharp.
struct AnimatedGIFView: NSViewRepresentable {
    private let url: URL?
    private let data: Data?
    var isPlaying: Bool
    var maxPixel: Int?

    init(url: URL, isPlaying: Bool, maxPixel: Int? = nil) {
        self.url = url
        self.data = nil
        self.isPlaying = isPlaying
        self.maxPixel = maxPixel
    }

    init(data: Data, isPlaying: Bool, maxPixel: Int? = nil) {
        self.url = nil
        self.data = data
        self.isPlaying = isPlaying
        self.maxPixel = maxPixel
    }

    func makeNSView(context: Context) -> GIFNSView {
        let view = GIFNSView()
        load(into: view)
        view.setPlaying(isPlaying)
        return view
    }

    func updateNSView(_ nsView: GIFNSView, context: Context) {
        nsView.maxPixel = maxPixel
        if let data {
            if nsView.loadedData != data || nsView.appliedMaxPixel != maxPixel {
                nsView.load(data: data)
            }
        } else if let url, nsView.currentURL != url || nsView.appliedMaxPixel != maxPixel {
            nsView.load(url: url)
        }
        nsView.setPlaying(isPlaying)
    }

    private func load(into view: GIFNSView) {
        if let data {
            view.load(data: data)
        } else if let url {
            view.load(url: url)
        }
    }

    final class GIFNSView: NSView {
        private(set) var currentURL: URL?
        private(set) var loadedData: Data?
        private(set) var appliedMaxPixel: Int?
        var maxPixel: Int?
        private var requestID = 0
        private var imageView = NSImageView()
        private var frames: [NSImage] = []
        private var delays: [Double] = []
        private var frameIndex = 0
        private var timer: Timer?
        private var wantsPlay = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.animates = false
            addSubview(imageView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            imageView.frame = bounds
        }

        func load(url: URL) {
            stopTimer()
            currentURL = url
            loadedData = nil
            appliedMaxPixel = maxPixel
            requestID += 1
            let request = requestID
            GIFFrameStore.load(url: url, data: nil, maxPixel: maxPixel) { [weak self] frames, delays in
                self?.apply(frames: frames, delays: delays, request: request)
            }
        }

        func load(data: Data) {
            stopTimer()
            currentURL = nil
            loadedData = data
            appliedMaxPixel = maxPixel
            requestID += 1
            let request = requestID
            GIFFrameStore.load(url: nil, data: data, maxPixel: maxPixel) { [weak self] frames, delays in
                self?.apply(frames: frames, delays: delays, request: request)
            }
        }

        private func apply(frames: [NSImage], delays: [Double], request: Int) {
            guard request == requestID else { return }
            self.frames = frames
            self.delays = delays
            frameIndex = 0
            imageView.image = frames.first
            if wantsPlay {
                startTimer()
            }
        }

        private func clearFrames() {
            frames = []
            delays = []
            frameIndex = 0
            imageView.image = nil
        }

        func setPlaying(_ playing: Bool) {
            wantsPlay = playing
            if playing {
                startTimer()
            } else {
                stopTimer()
            }
        }

        private func startTimer() {
            stopTimer()
            guard frames.count > 1 else { return }
            scheduleNext()
        }

        private func scheduleNext() {
            let delay = delays.indices.contains(frameIndex) ? max(delays[frameIndex], 0.02) : 0.1
            timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.frameIndex = (self.frameIndex + 1) % self.frames.count
                self.imageView.image = self.frames[self.frameIndex]
                if self.wantsPlay {
                    self.scheduleNext()
                }
            }
            if let timer {
                RunLoop.main.add(timer, forMode: .common)
            }
        }

        private func stopTimer() {
            timer?.invalidate()
            timer = nil
        }

        deinit {
            stopTimer()
        }
    }
}
