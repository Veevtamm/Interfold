import Foundation

/// Platform extractor contract. Register implementations in `SocialPostParser.registry`.
protocol SocialMediaExtracting {
    static var platform: SocialPlatform { get }
    static func canHandle(_ url: URL) -> Bool
    static func extract(from url: URL) async throws -> [RemoteMediaAsset]
}

extension InstagramMediaExtractor: SocialMediaExtracting {
    static var platform: SocialPlatform { .instagram }
}

extension XMediaExtractor: SocialMediaExtracting {
    static var platform: SocialPlatform { .x }
}

extension ThreadsMediaExtractor: SocialMediaExtracting {
    static var platform: SocialPlatform { .threads }
}

extension PinterestMediaExtractor: SocialMediaExtracting {
    static var platform: SocialPlatform { .pinterest }
}

extension TumblrMediaExtractor: SocialMediaExtracting {
    static var platform: SocialPlatform { .tumblr }
}

extension TelegramMediaExtractor: SocialMediaExtracting {
    static var platform: SocialPlatform { .telegram }
}
