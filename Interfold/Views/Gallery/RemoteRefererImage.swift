import AppKit
import AVFoundation
import SwiftUI

/// Loads a remote preview image (or video poster frame), sending optional Referer for CDN gating.
/// No extra fill — letterboxing uses the parent card background (Figma `#f5f5f5`).
struct RemoteRefererImage: View {
    @Environment(\.appTheme) private var theme

    let url: URL
    var referer: URL?
    var kind: MediaKind = .image

    @State private var image: NSImage?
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(kind.rawValue)-\(url.absoluteString)") {
            await load()
        }
    }

    private func load() async {
        image = nil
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
            guard (200..<300).contains(response.statusCode),
                  let loaded = NSImage(data: data) else {
                failed = true
                return
            }
            image = loaded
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
