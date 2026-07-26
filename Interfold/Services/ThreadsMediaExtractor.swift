import Foundation

enum ThreadsMediaExtractor {
    private static let postRegex = try! NSRegularExpression(
        pattern: #"threads\.(?:net|com)/(?:@(?<user>[^/]+)/)?post/(?<code>[A-Za-z0-9_-]+)"#,
        options: [.caseInsensitive]
    )

    static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "threads.net"
            || host == "www.threads.net"
            || host == "threads.com"
            || host == "www.threads.com"
    }

    static func extract(from url: URL) async throws -> [RemoteMediaAsset] {
        guard let code = postCode(from: url) else {
            throw SocialPostParserError.missingPostID
        }
        let handleHint = username(from: url)
        let canonical = URL(string: "https://www.threads.net/post/\(code)")!

        if let assets = try? await extractViaWebpage(code: code, postURL: canonical, handleHint: handleHint),
           !assets.isEmpty {
            return assets
        }
        if let assets = try? await extractViaEmbed(code: code, postURL: canonical, handleHint: handleHint),
           !assets.isEmpty {
            return assets
        }
        throw SocialPostParserError.unavailable
    }

    static func postCode(from url: URL) -> String? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = postRegex.firstMatch(in: value, range: range),
              let codeRange = Range(match.range(withName: "code"), in: value) else {
            return nil
        }
        return String(value[codeRange])
    }

    static func username(from url: URL) -> String? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = postRegex.firstMatch(in: value, range: range),
              let userRange = Range(match.range(withName: "user"), in: value),
              match.range(withName: "user").location != NSNotFound else {
            return nil
        }
        return String(value[userRange])
    }

    // MARK: - Strategies

    private static func extractViaWebpage(
        code: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        try await SocialHTML.extractFromPage(
            postURL,
            extraHeaders: ["Referer": "https://www.threads.net/"],
            useCookieSession: true,
            patterns: [
                #""video_url"\s*:\s*"([^"]+)""#,
                #""display_url"\s*:\s*"([^"]+)""#,
                #"(https://scontent[^"'\s]+)"#,
                #"(https://[^"'\s]*fbcdn[^"'\s]+\.(?:mp4|jpg|jpeg|png|webp)[^"'\s]*)"#,
            ],
            handle: handleHint,
            referer: URL(string: "https://www.threads.net/"),
            urlFilter: isMediaURL,
            validateHTML: { html in
                if html.contains("/login") && !html.contains("scontent") && SocialHTML.ogMediaURLs(in: html).isEmpty {
                    throw SocialPostParserError.unavailable
                }
            }
        )
    }

    private static func extractViaEmbed(
        code: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        // Threads reuses Instagram-like embed markup for some public posts.
        guard let embedURL = URL(string: "https://www.threads.net/embed/post/\(code)") else {
            throw SocialPostParserError.parseFailed("Bad Threads embed URL")
        }
        return try await SocialHTML.extractFromPage(
            embedURL,
            extraHeaders: ["Referer": "https://www.threads.net/"],
            patterns: [
                #"<video[^>]+src="([^"]+)""#,
                #"<img[^>]+src="(https://scontent[^"]+)""#,
                #"(https://scontent[^"'\s]+)"#,
            ],
            handle: handleHint,
            referer: URL(string: "https://www.threads.net/"),
            postURL: postURL,
            urlFilter: isMediaURL
        )
    }

    private static func isMediaURL(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        let path = url.absoluteString.lowercased()
        if path.contains("profile") || path.contains("avatar") { return false }
        return host.contains("cdninstagram")
            || host.contains("fbcdn")
            || host.contains("threads")
            || path.contains(".mp4")
            || MediaExtensions.kind(for: url) != nil
    }
}
