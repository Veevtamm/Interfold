import Foundation

enum TelegramMediaExtractor {
    /// Public posts: `t.me/channel/123`, `telegram.me/s/channel/123`
    private static let postRegex = try! NSRegularExpression(
        pattern: #"(?:t\.me|telegram\.me)/(?:s/)?(?<channel>[A-Za-z0-9_]+)/(?<id>\d+)"#,
        options: [.caseInsensitive]
    )

    static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "t.me"
            || host == "telegram.me"
            || host == "www.t.me"
            || host == "www.telegram.me"
    }

    static func extract(from url: URL) async throws -> [RemoteMediaAsset] {
        guard let parsed = postIdentity(from: url) else {
            // Single invite / username without message id — not a media post.
            throw SocialPostParserError.missingPostID
        }
        // Private t.me/c/... links need auth — reject.
        if parsed.channel == "c" || parsed.channel.lowercased() == "joinchat" {
            throw SocialPostParserError.unavailable
        }

        let canonical = URL(string: "https://t.me/\(parsed.channel)/\(parsed.id)")!
        guard let embedURL = URL(string: "https://t.me/\(parsed.channel)/\(parsed.id)?embed=1&mode=tme") else {
            throw SocialPostParserError.parseFailed("Bad Telegram embed URL")
        }

        let (data, response) = try await SocialHTTP.get(embedURL)
        guard (200..<300).contains(response.statusCode) else {
            throw SocialPostParserError.httpStatus(response.statusCode)
        }

        let html = SocialHTML.decodeEntities(String(decoding: data, as: UTF8.self))
        if html.contains("tgme_widget_message_error") || html.localizedCaseInsensitiveContains("Post not found") {
            throw SocialPostParserError.unavailable
        }

        var urls: [URL] = []

        // Photos (often CSS background-image)
        urls.append(contentsOf: SocialHTML.matchURLs(
            patterns: [
                #"tgme_widget_message_photo_wrap[^>]+background-image:\s*url\('([^']+)'\)"#,
                #"tgme_widget_message_photo_wrap[^>]+background-image:\s*url\(&quot;([^&]+)&quot;\)"#,
                #"<a class="[^"]*tgme_widget_message_photo[^"]*"[^>]+href="(https://[^"]+)""#,
            ],
            in: html
        ))

        // Videos
        urls.append(contentsOf: SocialHTML.matchURLs(
            patterns: [
                #"<video[^>]+src="(https://[^"]+)""#,
                #"<source[^>]+src="(https://[^"]+\.mp4[^"]*)""#,
                #"tgme_widget_message_video_player[^>]+href="(https://[^"]+)""#,
            ],
            in: html
        ))

        // Documents that are images/videos
        urls.append(contentsOf: SocialHTML.matchURLs(
            patterns: [
                #"<a class="[^"]*tgme_widget_message_document_wrap[^"]*"[^>]+href="(https://[^"]+)""#,
            ],
            in: html
        ))

        // Fallback og tags on non-embed page
        if urls.isEmpty {
            let (pageData, pageResponse) = try await SocialHTTP.get(canonical)
            if (200..<300).contains(pageResponse.statusCode) {
                let pageHTML = SocialHTML.decodeEntities(String(decoding: pageData, as: UTF8.self))
                urls.append(contentsOf: SocialHTML.ogMediaURLs(in: pageHTML))
            }
        }

        // Skip tiny profile avatars in channel header if they slipped in
        urls = urls.filter { url in
            let s = url.absoluteString
            return s.contains("cdn") || s.contains("telesco") || s.contains("telegram")
        }

        let assets = SocialHTML.makeAssets(
            from: urls,
            handle: parsed.channel,
            postURL: canonical,
            referer: canonical
        )
        guard !assets.isEmpty else { throw SocialPostParserError.emptyMedia }
        return assets
    }

    static func postIdentity(from url: URL) -> (channel: String, id: String)? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = postRegex.firstMatch(in: value, range: range),
              let channelRange = Range(match.range(withName: "channel"), in: value),
              let idRange = Range(match.range(withName: "id"), in: value) else {
            return nil
        }
        return (String(value[channelRange]), String(value[idRange]))
    }
}
