import AppKit
import ImageIO
import SwiftUI

/// Animated GIF without controls; pauses when `isPlaying` is false.
struct AnimatedGIFView: NSViewRepresentable {
    let url: URL
    var isPlaying: Bool

    func makeNSView(context: Context) -> GIFNSView {
        let view = GIFNSView()
        view.load(url: url)
        view.setPlaying(isPlaying)
        return view
    }

    func updateNSView(_ nsView: GIFNSView, context: Context) {
        if nsView.currentURL != url {
            nsView.load(url: url)
        }
        nsView.setPlaying(isPlaying)
    }

    final class GIFNSView: NSView {
        private(set) var currentURL: URL?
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
            frames = []
            delays = []
            frameIndex = 0

            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return }
            let count = CGImageSourceGetCount(source)
            for i in 0..<count {
                guard let cg = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
                frames.append(NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)))
                delays.append(Self.frameDelay(source: source, index: i))
            }
            imageView.image = frames.first
            if wantsPlay {
                startTimer()
            }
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

        private static func frameDelay(source: CGImageSource, index: Int) -> Double {
            let defaultDelay = 0.1
            guard
                let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            else { return defaultDelay }

            if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0 {
                return unclamped
            }
            if let delay = gif[kCGImagePropertyGIFDelayTime] as? Double, delay > 0 {
                return delay
            }
            return defaultDelay
        }

        deinit {
            stopTimer()
        }
    }
}
