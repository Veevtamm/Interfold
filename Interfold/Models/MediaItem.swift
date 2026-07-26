import Foundation

enum MediaKind: String, Sendable, Equatable {
    case image
    case gif
    case video
}

struct MediaItem: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let kind: MediaKind
    let fileName: String
    let byteSize: Int64
    let modifiedAt: Date

    init(url: URL, kind: MediaKind, byteSize: Int64, modifiedAt: Date) {
        self.url = url
        self.kind = kind
        self.byteSize = byteSize
        self.modifiedAt = modifiedAt
        self.fileName = url.lastPathComponent
        self.id = url.path
    }
}

enum MediaExtensions {
    static let images: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "bmp",
    ]
    static let gifs: Set<String> = ["gif"]
    static let videos: Set<String> = ["mp4", "mov", "m4v"]

    static func kind(for url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        if gifs.contains(ext) { return .gif }
        if videos.contains(ext) { return .video }
        if images.contains(ext) { return .image }
        return nil
    }
}
