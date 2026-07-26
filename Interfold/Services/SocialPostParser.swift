import Foundation

/// Resolves public social post URLs into direct media download URLs.
///
/// Two-step flow for UI:
/// 1. `parse` → full list of `RemoteMediaAsset` (show thumbnails / checkboxes)
/// 2. `RemoteMediaDownloader.download` → only the selected assets
enum SocialPostParser {
    /// Order = platform detection priority.
    private static let registry: [any SocialMediaExtracting.Type] = [
        InstagramMediaExtractor.self,
        XMediaExtractor.self,
        ThreadsMediaExtractor.self,
        PinterestMediaExtractor.self,
        TumblrMediaExtractor.self,
        TelegramMediaExtractor.self,
    ]

    static func platform(for url: URL) -> SocialPlatform? {
        registry.first { $0.canHandle(url) }?.platform
    }

    static func parse(_ url: URL) async throws -> [RemoteMediaAsset] {
        guard let extractor = registry.first(where: { $0.canHandle(url) }) else {
            throw SocialPostParserError.unsupportedURL
        }
        return try await extractor.extract(from: url)
    }

    static func parse(_ link: String) async throws -> [RemoteMediaAsset] {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else {
            throw SocialPostParserError.unsupportedURL
        }
        return try await parse(url)
    }
}
