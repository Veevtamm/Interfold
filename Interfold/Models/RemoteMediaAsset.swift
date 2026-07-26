import Foundation

/// Media file resolved from a public social post URL (not yet saved to disk).
struct RemoteMediaAsset: Sendable, Equatable, Identifiable {
    let id: String
    let downloadURL: URL
    let kind: MediaKind
    let suggestedFileName: String
    let sourcePostURL: URL
    let index: Int
    /// Some CDNs require a matching Referer when downloading.
    let referer: URL?

    init(
        downloadURL: URL,
        kind: MediaKind,
        suggestedFileName: String,
        sourcePostURL: URL,
        index: Int,
        referer: URL? = nil
    ) {
        self.downloadURL = downloadURL
        self.kind = kind
        self.suggestedFileName = suggestedFileName
        self.sourcePostURL = sourcePostURL
        self.index = index
        self.referer = referer
        self.id = "\(sourcePostURL.absoluteString)#\(index)-\(downloadURL.absoluteString)"
    }
}

enum SocialPlatform: String, Sendable, Equatable {
    case instagram
    case x
    case threads
    case pinterest
    case tumblr
    case telegram
}

enum SocialPostParserError: Error, LocalizedError, Equatable {
    case unsupportedURL
    case missingPostID
    case emptyMedia
    case unavailable
    case httpStatus(Int)
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedURL:
            // Figma `4666:642`
            return "Only Ig, Tg, X, Pinterest or Tumblr links"
        case .missingPostID:
            return "Could not find a post id in this URL."
        case .emptyMedia:
            return "No downloadable media found in this post."
        case .unavailable:
            return "Post is unavailable, private, or blocked anonymous access."
        case .httpStatus(let code):
            return "Remote server returned HTTP \(code)."
        case .parseFailed(let detail):
            return "Failed to parse post: \(detail)"
        }
    }
}
