import Foundation

enum TumblrMediaExtractor {
    /// `blog.tumblr.com/post/ID`, `www.tumblr.com/blogname/ID`, `www.tumblr.com/blog/view/blogname/ID`
    private static let postRegex = try! NSRegularExpression(
        pattern: #"(?:(?<blog>[a-z0-9_-]+)\.tumblr\.com/post/(?<id>\d+)|tumblr\.com/(?:blog/view/)?(?<blog2>[a-z0-9_-]+)/(?:post/)?(?<id2>\d+))"#,
        options: [.caseInsensitive]
    )

    private static let webpagePatterns = [
        #""videoUrl"\s*:\s*"(https://[^"]+\.mp4[^"]*)""#,
        #""url"\s*:\s*"(https://\d+\.media\.tumblr\.com/[^"]+)""#,
        #""url"\s*:\s*"(https://[^"]+\.tumblr\.com/[^"]+\.(?:jpg|jpeg|png|gif|mp4)[^"]*)""#,
        #"<source[^>]+src="(https://[^"]+\.mp4[^"]*)""#,
        #"<img[^>]+src="(https://\d+\.media\.tumblr\.com/[^"]+)""#,
    ]

    private static let legacyPatterns = [
        #"(https://\d+\.media\.tumblr\.com/[^"'\\\s]+)"#,
        #"(https://[^"'\\\s]+\.tumblr\.com/video_file/[^"'\\\s]+)"#,
    ]

    static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "tumblr.com"
            || host.hasSuffix(".tumblr.com")
            || host == "www.tumblr.com"
    }

    static func extract(from url: URL) async throws -> [RemoteMediaAsset] {
        guard let parsed = postIdentity(from: url) else {
            throw SocialPostParserError.missingPostID
        }
        let canonical = URL(string: "https://www.tumblr.com/\(parsed.blog)/\(parsed.id)")!

        if let assets = try? await extractViaWebpage(blog: parsed.blog, postURL: canonical),
           !assets.isEmpty {
            return assets
        }
        if let assets = try? await extractViaLegacyBlog(blog: parsed.blog, postID: parsed.id, postURL: canonical),
           !assets.isEmpty {
            return assets
        }
        throw SocialPostParserError.unavailable
    }

    static func postIdentity(from url: URL) -> (blog: String, id: String)? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = postRegex.firstMatch(in: value, range: range) else { return nil }

        let blogRange = Range(match.range(withName: "blog"), in: value)
            ?? Range(match.range(withName: "blog2"), in: value)
        let idRange = Range(match.range(withName: "id"), in: value)
            ?? Range(match.range(withName: "id2"), in: value)
        guard let blogRange, let idRange else { return nil }
        return (String(value[blogRange]), String(value[idRange]))
    }

    // MARK: - Strategies

    private static func extractViaWebpage(
        blog: String,
        postURL: URL
    ) async throws -> [RemoteMediaAsset] {
        try await SocialHTML.extractFromPage(
            postURL,
            patterns: webpagePatterns,
            handle: blog,
            referer: URL(string: "https://www.tumblr.com/"),
            urlFilter: isNotAvatar
        )
    }

    /// Older blog subdomain pages sometimes expose clearer media markup.
    private static func extractViaLegacyBlog(
        blog: String,
        postID: String,
        postURL: URL
    ) async throws -> [RemoteMediaAsset] {
        guard let legacy = URL(string: "https://\(blog).tumblr.com/post/\(postID)") else {
            throw SocialPostParserError.parseFailed("Bad Tumblr URL")
        }
        return try await SocialHTML.extractFromPage(
            legacy,
            patterns: legacyPatterns,
            handle: blog,
            referer: legacy,
            postURL: postURL,
            urlFilter: isNotAvatar
        )
    }

    private static func isNotAvatar(_ url: URL) -> Bool {
        let s = url.absoluteString
        return !s.contains("_avatar") && !s.contains("/avatar")
    }
}
