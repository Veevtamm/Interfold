import AppKit
import AVFoundation
import ImageIO
import SwiftUI

/// Loads a remote preview image (or video poster frame), sending optional Referer for CDN gating.
/// No extra fill — letterboxing uses the parent card background (Figma `#f5f5f5`).
struct RemoteRefererImage: View {
    @Environment(\.appTheme) private var theme

    let url: URL
    var referer: URL?
    var kind: MediaKind = .image
    /// Hover in the import card: play GIF / video over the still, muted.
    var isPlaying: Bool = false

    @State private var image: NSImage?
    @State private var gifData: Data?
    @State private var failed = false
    @State private var loading = true

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if failed {
                Image(systemName: kind == .video ? "video" : "photo")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(theme.text.opacity(0.35))
            } else if loading {
                ProgressView()
                    .controlSize(.small)
            }

            if isPlaying {
                MutedKindPlayback(
                    kind: kind,
                    url: url,
                    data: gifData,
                    httpHeaderFields: playbackHeaders
                )
                .transaction { $0.disablesAnimations = true }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(kind.rawValue)-\(url.absoluteString)") {
            await load()
        }
    }

    /// CDN gates (Instagram and others) reject a bare AVFoundation request.
    private var playbackHeaders: [String: String]? {
        guard !url.isFileURL else { return nil }
        var headers = ["User-Agent": SocialHTTP.browserUserAgent]
        if let referer {
            headers["Referer"] = referer.absoluteString
        }
        return headers
    }

    private static func thumbnail(from data: Data, maxPixel: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    private func load() async {
        image = nil
        gifData = nil
        failed = false
        loading = true
        defer { loading = false }
        if kind == .video {
            await loadVideoPoster()
            return
        }
        do {
            var headers: [String: String] = [:]
            if let referer {
                headers["Referer"] = referer.absoluteString
            }
            let (data, response) = try await SocialHTTP.get(url, extraHeaders: headers, retries: 2)
            guard (200..<300).contains(response.statusCode) else {
                failed = true
                return
            }
            let still = await Task.detached(priority: .userInitiated) {
                Self.thumbnail(from: data, maxPixel: 720)
            }.value
            guard let still else {
                failed = true
                return
            }
            if kind == .gif {
                gifData = data
            }
            image = still
        } catch {
            failed = true
        }
    }

    private func loadVideoPoster() async {
        var options: [String: Any] = [:]
        if let referer {
            options["AVURLAssetHTTPHeaderFieldsKey"] = [
                "Referer": referer.absoluteString,
                "User-Agent": SocialHTTP.browserUserAgent
            ]
        }
        let asset = AVURLAsset(url: url, options: options)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        do {
            let cgImage = try await generator.image(at: .zero).image
            image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        } catch {
            do {
                var headers: [String: String] = [:]
                if let referer {
                    headers["Referer"] = referer.absoluteString
                }
                let (data, response) = try await SocialHTTP.get(url, extraHeaders: headers, retries: 2)
                guard (200..<300).contains(response.statusCode) else {
                    failed = true
                    return
                }
                if let loaded = NSImage(data: data) {
                    image = loaded
                    return
                }
                let temp = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(url.pathExtension.isEmpty ? "mp4" : url.pathExtension)
                try data.write(to: temp)
                defer { try? FileManager.default.removeItem(at: temp) }
                let local = AVURLAsset(url: temp)
                let localGen = AVAssetImageGenerator(asset: local)
                localGen.appliesPreferredTrackTransform = true
                localGen.maximumSize = CGSize(width: 720, height: 720)
                let cgImage = try await localGen.image(at: .zero).image
                image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            } catch {
                failed = true
            }
        }
    }
}

/// Mute GIF / video over a still. Still stays underneath until the player is ready.
struct MutedKindPlayback: View {
    var kind: MediaKind
    var url: URL?
    var data: Data?
    var httpHeaderFields: [String: String]?

    var body: some View {
        playback
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var playback: some View {
        switch kind {
        case .gif:
            if let data {
                AnimatedGIFView(data: data, isPlaying: true, maxPixel: 720)
            } else if let url, url.isFileURL {
                AnimatedGIFView(url: url, isPlaying: true, maxPixel: 720)
            }
        case .video:
            if let url {
                MutedLoopingVideoView(
                    url: url,
                    isPlaying: true,
                    httpHeaderFields: httpHeaderFields
                )
            }
        case .image:
            EmptyView()
        }
    }
}
