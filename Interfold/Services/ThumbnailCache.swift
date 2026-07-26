import AppKit
import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Sync memory layer (NSCache is thread-safe). Kept outside the actor so cells can
/// paint a warm hit on the first frame without awaiting.
private final class ThumbnailMemoryStore: @unchecked Sendable {
    static let shared = ThumbnailMemoryStore()

    private let cache = NSCache<NSString, NSImage>()

    private init() {
        // ~2 screens at 12 columns, plus scroll headroom.
        cache.countLimit = 800
    }

    func image(for key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: NSImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }
}

/// Concurrent thumbnail loader. Actor only coordinates in-flight tasks; decode/IO runs in parallel.
actor ThumbnailCache {
    static let shared = ThumbnailCache()

    /// Gallery cells are ~100–200pt; 256 covers 2× retina without over-decoding.
    private let maxPixelSize: CGFloat = 256
    private let diskRoot: URL
    private var inflight: [String: Task<NSImage?, Never>] = [:]

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        // v2: keys include mtime/size (path-only v1 left orphaned on purpose).
        diskRoot = caches.appendingPathComponent("Interfold/Thumbnails/v2", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskRoot, withIntermediateDirectories: true)
    }

    /// path|size|mtime — changes when the file is replaced in place.
    nonisolated static func cacheKey(for item: MediaItem) -> String {
        "\(item.id)|\(item.byteSize)|\(item.modifiedAt.timeIntervalSince1970)"
    }

    /// Instant hit for cells already scrolled past (no await / no placeholder frame).
    nonisolated func cachedImage(for item: MediaItem) -> NSImage? {
        ThumbnailMemoryStore.shared.image(for: Self.cacheKey(for: item))
    }

    /// Warm lookup when only a file URL is known (Viewer video poster).
    nonisolated func cachedImage(forFileAt url: URL) -> NSImage? {
        guard let item = provisionalItem(at: url) else { return nil }
        return cachedImage(for: item)
    }

    func image(for item: MediaItem) async -> NSImage? {
        let key = Self.cacheKey(for: item)
        if let cached = ThumbnailMemoryStore.shared.image(for: key) {
            return cached
        }

        if let existing = inflight[key] {
            return await existing.value
        }

        let diskURL = diskFileURL(for: key)
        let pixelSize = maxPixelSize
        let task = Task<NSImage?, Never> {
            await Self.load(item: item, cacheKey: key, diskURL: diskURL, maxPixelSize: pixelSize)
        }
        inflight[key] = task
        let image = await task.value
        inflight[key] = nil
        return image
    }

    /// Warm memory/disk for the first gallery rows so cells paint without placeholders.
    func prefetch(_ items: [MediaItem]) {
        for item in items {
            let key = Self.cacheKey(for: item)
            if ThumbnailMemoryStore.shared.image(for: key) != nil { continue }
            if inflight[key] != nil { continue }
            let diskURL = diskFileURL(for: key)
            let pixelSize = maxPixelSize
            let task = Task<NSImage?, Never> {
                await Self.load(item: item, cacheKey: key, diskURL: diskURL, maxPixelSize: pixelSize)
            }
            inflight[key] = task
            Task {
                _ = await task.value
                if inflight[key] == task {
                    inflight[key] = nil
                }
            }
        }
    }

    private func diskFileURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return diskRoot.appendingPathComponent("\(digest).jpg")
    }

    /// Best-effort MediaItem from on-disk attributes (Viewer warm path).
    nonisolated private func provisionalItem(at url: URL) -> MediaItem? {
        guard let kind = MediaExtensions.kind(for: url) else { return nil }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = Int64(values?.fileSize ?? 0)
        let modified = values?.contentModificationDate ?? .distantPast
        return MediaItem(url: url, kind: kind, byteSize: size, modifiedAt: modified)
    }

    // MARK: - Load pipeline (runs off the actor, concurrent)

    nonisolated private static func load(
        item: MediaItem,
        cacheKey: String,
        diskURL: URL,
        maxPixelSize: CGFloat
    ) async -> NSImage? {
        if let cached = ThumbnailMemoryStore.shared.image(for: cacheKey) {
            return cached
        }

        if let fromDisk = loadDiskJPEG(at: diskURL) {
            ThumbnailMemoryStore.shared.store(fromDisk, for: cacheKey)
            return fromDisk
        }

        // Prefer Quick Look (Finder thumbnail cache) — fast for HEIC / video / common formats.
        var generated = await makeQuickLookThumbnail(url: item.url, maxPixelSize: maxPixelSize)
        if generated == nil {
            switch item.kind {
            case .image, .gif:
                generated = makeImageThumbnail(url: item.url, maxPixelSize: maxPixelSize)
            case .video:
                generated = makeVideoPoster(url: item.url, maxPixelSize: maxPixelSize)
            }
        }

        guard let image = generated else { return nil }
        ThumbnailMemoryStore.shared.store(image, for: cacheKey)

        let writeURL = diskURL
        Task.detached(priority: .utility) {
            writeJPEG(image, to: writeURL)
        }
        return image
    }

    nonisolated private static func makeQuickLookThumbnail(
        url: URL,
        maxPixelSize: CGFloat
    ) async -> NSImage? {
        let scale: CGFloat = 2
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: maxPixelSize, height: maxPixelSize),
            scale: scale,
            representationTypes: .thumbnail
        )
        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                guard let representation else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: representation.nsImage)
            }
        }
    }

    nonisolated private static func loadDiskJPEG(at url: URL) -> NSImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceShouldCache: true]
        guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    nonisolated private static func writeJPEG(_ image: NSImage, to url: URL) {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.82]
        CGImageDestinationAddImage(destination, cgImage, props as CFDictionary)
        CGImageDestinationFinalize(destination)
    }

    /// Prefer embedded EXIF/preview when present; full decode only if absent.
    nonisolated private static func makeImageThumbnail(url: URL, maxPixelSize: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceShouldCache: false,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    nonisolated private static func makeVideoPoster(url: URL, maxPixelSize: CGFloat) -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        let time = CMTime(seconds: 0.1, preferredTimescale: 600)
        do {
            let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
            return NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
        } catch {
            return nil
        }
    }
}
