import AppKit
import AVFoundation
import AVKit
import QuartzCore
import SwiftUI

private enum GalleryVideoLoop {
    static let seconds: Double = 10
}

/// Mute preview: no controls, loops first 10 seconds.
/// Layer stays clear until the item is ready so the still underneath can show through.
/// `httpHeaderFields` — remote import previews (Referer / User-Agent). Gallery files omit them.
struct MutedLoopingVideoView: NSViewRepresentable {
    let url: URL
    var isPlaying: Bool
    var httpHeaderFields: [String: String]? = nil

    func makeNSView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        context.coordinator.attach(to: view, url: url, httpHeaderFields: httpHeaderFields)
        context.coordinator.setPlaying(isPlaying)
        return view
    }

    func updateNSView(_ nsView: PlayerContainerView, context: Context) {
        if context.coordinator.currentURL != url {
            context.coordinator.attach(to: nsView, url: url, httpHeaderFields: httpHeaderFields)
        }
        context.coordinator.setPlaying(isPlaying)
    }

    static func dismantleNSView(_ nsView: PlayerContainerView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        private(set) var currentURL: URL?
        private var player: AVPlayer?
        private var endObserver: Any?
        private var loopObserver: Any?
        private var statusObservation: NSKeyValueObservation?
        private weak var container: PlayerContainerView?
        private var wantsPlay = false

        func attach(to view: PlayerContainerView, url: URL, httpHeaderFields: [String: String]?) {
            tearDown()
            container = view
            currentURL = url
            view.setPlaybackVisible(false)

            let item = Self.makeItem(url: url, httpHeaderFields: httpHeaderFields)
            let player = AVPlayer(playerItem: item)
            player.isMuted = true
            player.volume = 0
            self.player = player
            view.playerLayer.player = player

            statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                guard let self, item.status == .readyToPlay else { return }
                DispatchQueue.main.async {
                    guard self.currentURL == url, self.player != nil else { return }
                    Self.disableAudioTracks(on: item)
                    self.container?.setPlaybackVisible(true)
                    if self.wantsPlay {
                        self.player?.play()
                    }
                }
            }

            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                self?.restart()
            }

            // Boundary once at 10s — not a periodic currentTime poll (AudioQueue crash).
            let loopAt = CMTime(seconds: GalleryVideoLoop.seconds, preferredTimescale: 600)
            loopObserver = player.addBoundaryTimeObserver(
                forTimes: [NSValue(time: loopAt)],
                queue: .main
            ) { [weak self] in
                self?.restart()
            }
        }

        func setPlaying(_ playing: Bool) {
            wantsPlay = playing
            guard playing else {
                player?.pause()
                return
            }
            if player?.currentItem?.status == .readyToPlay {
                player?.play()
            }
        }

        private func restart() {
            guard player != nil, wantsPlay else { return }
            player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            player?.play()
        }

        func tearDown() {
            statusObservation?.invalidate()
            statusObservation = nil
            if let loopObserver, let player {
                player.removeTimeObserver(loopObserver)
            }
            loopObserver = nil
            if let endObserver {
                NotificationCenter.default.removeObserver(endObserver)
            }
            endObserver = nil
            container?.playerLayer.player = nil
            container?.setPlaybackVisible(false)
            if let player {
                player.pause()
                player.replaceCurrentItem(with: nil)
            }
            player = nil
            currentURL = nil
        }

        private static func makeItem(url: URL, httpHeaderFields: [String: String]?) -> AVPlayerItem {
            guard let httpHeaderFields, !httpHeaderFields.isEmpty else {
                return AVPlayerItem(url: url)
            }
            let asset = AVURLAsset(
                url: url,
                options: ["AVURLAssetHTTPHeaderFieldsKey": httpHeaderFields]
            )
            return AVPlayerItem(asset: asset)
        }

        /// Previews are mute — drop audio so CoreMedia doesn't spawn AudioQueue.
        private static func disableAudioTracks(on item: AVPlayerItem) {
            for track in item.tracks where track.assetTrack?.mediaType == .audio {
                track.isEnabled = false
            }
        }
    }

    final class PlayerContainerView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            let root = CALayer()
            root.backgroundColor = NSColor.clear.cgColor
            layer = root
            playerLayer.videoGravity = .resizeAspect
            playerLayer.backgroundColor = NSColor.clear.cgColor
            playerLayer.isHidden = true
            root.addSublayer(playerLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            playerLayer.frame = bounds
        }

        func setPlaybackVisible(_ visible: Bool) {
            playerLayer.isHidden = !visible
        }
    }
}

/// System macOS player for Viewer.
/// Poster (first frame) sits under the player until `AVPlayerItem` is ready — avoids the
/// default black `AVPlayerView` flash. Player chrome is cleared so letterboxing matches theme.
struct SystemVideoPlayer: View {
    let url: URL
    @Binding var isPlaying: Bool

    @State private var aspectRatio: CGFloat?
    @State private var poster: NSImage?
    @State private var isPlayerReady = false

    private var resolvedAspect: CGFloat {
        if let aspectRatio, aspectRatio > 0.01 { return aspectRatio }
        if let poster, poster.size.height > 1 {
            return poster.size.width / poster.size.height
        }
        return 16 / 9
    }

    var body: some View {
        GeometryReader { geo in
            let fitted = Self.fittedSize(in: geo.size, aspectRatio: resolvedAspect)
            ZStack {
                if let poster {
                    Image(nsImage: poster)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: fitted.width, height: fitted.height)
                }

                SystemAVPlayerView(url: url, isPlaying: $isPlaying) { readyURL in
                    guard readyURL == url else { return }
                    isPlayerReady = true
                }
                .opacity(isPlayerReady ? 1 : 0)
                .allowsHitTesting(isPlayerReady)
                .frame(width: fitted.width, height: fitted.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .task(id: url) {
            isPlayerReady = false
            if let cached = ThumbnailCache.shared.cachedImage(forFileAt: url) {
                poster = cached
            } else {
                poster = nil
            }
            aspectRatio = nil

            async let ratioTask = Self.loadAspectRatio(for: url)
            async let frameTask = Self.loadFirstFrame(for: url)

            if let ratio = await ratioTask {
                aspectRatio = ratio
            }
            if let frame = await frameTask {
                poster = frame
            }
        }
    }

    private static func fittedSize(in container: CGSize, aspectRatio: CGFloat) -> CGSize {
        let ratio = max(aspectRatio, 0.01)
        let containerRatio = container.width / max(container.height, 1)
        if containerRatio > ratio {
            let height = container.height
            return CGSize(width: height * ratio, height: height)
        } else {
            let width = container.width
            return CGSize(width: width, height: width / ratio)
        }
    }

    private static func loadAspectRatio(for url: URL) async -> CGFloat? {
        let asset = AVURLAsset(url: url)
        do {
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard let track = tracks.first else { return nil }
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let transformed = size.applying(transform)
            let width = abs(transformed.width)
            let height = abs(transformed.height)
            guard width > 1, height > 1 else { return nil }
            return width / height
        } catch {
            return nil
        }
    }

    private static func loadFirstFrame(for url: URL) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = Self.viewerPosterMaxSize()

        if let image = try? await Self.cgImage(generator, at: .zero) {
            return image
        }
        let fallback = CMTime(seconds: 0.05, preferredTimescale: 600)
        return try? await Self.cgImage(generator, at: fallback)
    }

    private static func cgImage(
        _ generator: AVAssetImageGenerator,
        at time: CMTime
    ) async throws -> NSImage {
        let (cgImage, _) = try await generator.image(at: time)
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }

    private static func viewerPosterMaxSize() -> CGSize {
        let screen = NSScreen.main
        let scale = screen?.backingScaleFactor ?? 2
        let frame = screen?.frame.size ?? CGSize(width: 1920, height: 1080)
        let side = max(frame.width, frame.height) * scale
        return CGSize(width: side, height: side)
    }
}

/// First click on floating Play must reach the control (window first-responder is a key sink).
private final class FirstClickAVPlayerView: AVPlayerView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct SystemAVPlayerView: NSViewRepresentable {
    let url: URL
    @Binding var isPlaying: Bool
    var onReady: (URL) -> Void

    func makeNSView(context: Context) -> AVPlayerView {
        let view = FirstClickAVPlayerView()
        view.controlsStyle = .floating
        view.videoGravity = .resizeAspect
        Self.clearBackground(of: view)
        context.coordinator.onReady = onReady
        context.coordinator.isPlayingBinding = $isPlaying
        context.coordinator.load(url, into: view, isPlaying: isPlaying)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        context.coordinator.onReady = onReady
        context.coordinator.isPlayingBinding = $isPlaying
        if context.coordinator.currentURL != url {
            context.coordinator.load(url, into: nsView, isPlaying: isPlaying)
        } else {
            context.coordinator.applyPlayingIfSwiftUIChanged(isPlaying, to: nsView)
        }
        Self.clearBackground(of: nsView)
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        coordinator.tearDown(nsView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// `AVPlayerView` defaults to opaque black; clear so Viewer theme shows through letterboxing.
    private static func clearBackground(of view: AVPlayerView) {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.sublayers?.forEach { layer in
            if layer is AVPlayerLayer {
                layer.backgroundColor = NSColor.clear.cgColor
            }
        }
        for subview in view.subviews {
            subview.wantsLayer = true
            subview.layer?.backgroundColor = NSColor.clear.cgColor
            subview.layer?.sublayers?.forEach { layer in
                if layer is AVPlayerLayer {
                    layer.backgroundColor = NSColor.clear.cgColor
                }
            }
        }
    }

    final class Coordinator {
        private(set) var currentURL: URL?
        var onReady: ((URL) -> Void)?
        var isPlayingBinding: Binding<Bool>?
        private var statusObservation: NSKeyValueObservation?
        private var timeControlObservation: NSKeyValueObservation?
        private weak var readyItem: AVPlayerItem?
        /// Avoid feedback when we drive play/pause from the binding.
        private var isApplyingPlayback = false
        /// Last play/pause SwiftUI asked for — ignore repeats so chrome Play isn't stomped.
        private var lastSwiftUIPlaying: Bool?

        func load(_ url: URL, into view: AVPlayerView, isPlaying: Bool) {
            tearDown(view, clearURL: false)

            let item = AVPlayerItem(url: url)
            let player = AVPlayer(playerItem: item)
            view.player = player
            currentURL = url
            readyItem = item
            SystemAVPlayerView.clearBackground(of: view)

            statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                guard let self, item === self.readyItem, item.status == .readyToPlay else { return }
                DispatchQueue.main.async {
                    guard item === self.readyItem, self.currentURL == url else { return }
                    SystemAVPlayerView.clearBackground(of: view)
                    self.onReady?(url)
                    self.syncReadyPlayback(on: view)
                }
            }

            timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
                guard let self, !self.isApplyingPlayback else { return }
                let playing = Self.isActivelyPlaying(player)
                DispatchQueue.main.async {
                    guard !self.isApplyingPlayback else { return }
                    if self.isPlayingBinding?.wrappedValue != playing {
                        self.isPlayingBinding?.wrappedValue = playing
                    }
                }
            }

            lastSwiftUIPlaying = isPlaying
            applyPlaying(isPlaying, to: view)
        }

        func applyPlayingIfSwiftUIChanged(_ playing: Bool, to view: AVPlayerView) {
            guard lastSwiftUIPlaying != playing else { return }
            lastSwiftUIPlaying = playing
            applyPlaying(playing, to: view)
        }

        /// Ready can land after the user already hit Play — don't force the load-time pause.
        private func syncReadyPlayback(on view: AVPlayerView) {
            guard let player = view.player else { return }
            if Self.isActivelyPlaying(player) {
                lastSwiftUIPlaying = true
                if isPlayingBinding?.wrappedValue != true {
                    isPlayingBinding?.wrappedValue = true
                }
                return
            }
            let wantsPlay = isPlayingBinding?.wrappedValue ?? false
            lastSwiftUIPlaying = wantsPlay
            applyPlaying(wantsPlay, to: view)
        }

        func applyPlaying(_ playing: Bool, to view: AVPlayerView) {
            guard let player = view.player else { return }
            let currentlyPlaying = Self.isActivelyPlaying(player)
            guard playing != currentlyPlaying else { return }
            isApplyingPlayback = true
            if playing {
                player.play()
            } else {
                player.pause()
            }
            isApplyingPlayback = false
        }

        func tearDown(_ view: AVPlayerView) {
            tearDown(view, clearURL: true)
        }

        private func tearDown(_ view: AVPlayerView, clearURL: Bool) {
            statusObservation?.invalidate()
            statusObservation = nil
            timeControlObservation?.invalidate()
            timeControlObservation = nil
            readyItem = nil
            isPlayingBinding = nil
            if let player = view.player {
                player.pause()
                player.replaceCurrentItem(with: nil)
            }
            view.player = nil
            if clearURL {
                currentURL = nil
            }
        }

        private static func isActivelyPlaying(_ player: AVPlayer) -> Bool {
            switch player.timeControlStatus {
            case .playing, .waitingToPlayAtSpecifiedRate:
                return true
            case .paused:
                return false
            @unknown default:
                return player.rate != 0
            }
        }
    }
}
