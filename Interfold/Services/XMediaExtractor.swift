import Foundation
import JavaScriptCore

enum XMediaExtractor {
    private static let statusIDRegex = try! NSRegularExpression(
        pattern: #"(?:twitter\.com|x\.com)/(?:#!/)?(?:[^/]+/)?status(?:es)?/(?<id>\d+)"#,
        options: [.caseInsensitive]
    )

    private static let handlePathRegex = try! NSRegularExpression(
        pattern: #"(?:twitter\.com|x\.com)/(?:#!/)?(?<user>[A-Za-z0-9_]+)/status(?:es)?/\d+"#,
        options: [.caseInsensitive]
    )

    static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "x.com"
            || host == "twitter.com"
            || host.hasSuffix(".x.com")
            || host.hasSuffix(".twitter.com")
            || host == "mobile.twitter.com"
            || host == "mobile.x.com"
    }

    static func extract(from url: URL) async throws -> [RemoteMediaAsset] {
        guard let tweetID = tweetID(from: url) else {
            throw SocialPostParserError.missingPostID
        }

        let handleHint = handle(from: url)
        let canonical = URL(string: "https://x.com/i/status/\(tweetID)")!

        let strategies: [() async throws -> [RemoteMediaAsset]] = [
            { try await extractViaSyndication(tweetID: tweetID, postURL: canonical, handleHint: handleHint) },
            { try await extractViaWebpage(tweetID: tweetID, postURL: canonical, handleHint: handleHint) },
        ]

        var lastError: Error = SocialPostParserError.unavailable
        for run in strategies {
            do {
                let assets = try await run()
                if !assets.isEmpty {
                    return assets
                }
                lastError = SocialPostParserError.emptyMedia
            } catch let error as SocialPostParserError {
                switch error {
                case .missingPostID:
                    throw error
                case .emptyMedia, .unavailable, .httpStatus, .parseFailed, .unsupportedURL:
                    lastError = error
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    static func tweetID(from url: URL) -> String? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = statusIDRegex.firstMatch(in: value, range: range),
              let idRange = Range(match.range(withName: "id"), in: value) else {
            return nil
        }
        return String(value[idRange])
    }

    static func handle(from url: URL) -> String? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = handlePathRegex.firstMatch(in: value, range: range),
              let userRange = Range(match.range(withName: "user"), in: value) else {
            return nil
        }
        let user = String(value[userRange])
        let reserved: Set<String> = ["i", "intent", "share", "hashtag", "search", "home"]
        return reserved.contains(user.lowercased()) ? nil : user
    }

    // MARK: - Syndication (public, no login)

    private static func extractViaSyndication(
        tweetID: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        var components = URLComponents(string: "https://cdn.syndication.twimg.com/tweet-result")!
        components.queryItems = [
            URLQueryItem(name: "id", value: tweetID),
            URLQueryItem(name: "lang", value: "en"),
            URLQueryItem(name: "token", value: syndicationToken(for: tweetID)),
        ]
        guard let endpoint = components.url else {
            throw SocialPostParserError.parseFailed("Bad syndication URL")
        }

        let (data, response) = try await SocialHTTP.get(
            endpoint,
            userAgent: SocialHTTP.googlebotUserAgent
        )

        guard (200..<300).contains(response.statusCode) else {
            throw SocialPostParserError.httpStatus(response.statusCode)
        }

        let json = try SocialHTTP.jsonObject(from: data)
        guard let root = json as? [String: Any] else {
            throw SocialPostParserError.parseFailed("Syndication JSON root")
        }

        var details = mediaDetails(from: root)
        if let quoted = root["quoted_tweet"] as? [String: Any] {
            details.append(contentsOf: mediaDetails(from: quoted))
        }

        let handle = screenName(from: root) ?? handleHint

        var assets: [RemoteMediaAsset] = []
        for (index, media) in details.enumerated() {
            if let videoURL = bestVideoVariant(in: media) {
                assets.append(
                    RemoteMediaAsset(
                        downloadURL: videoURL,
                        kind: .video,
                        suggestedFileName: SocialHTML.suggestedFileName(
                            handle: handle,
                            index: index + 1,
                            ext: "mp4"
                        ),
                        sourcePostURL: postURL,
                        index: index
                    )
                )
                continue
            }

            if let imageURL = imageURL(in: media) {
                let ext = imageURL.pathExtension.isEmpty ? "jpg" : imageURL.pathExtension.lowercased()
                assets.append(
                    RemoteMediaAsset(
                        downloadURL: imageURL,
                        kind: .image,
                        suggestedFileName: SocialHTML.suggestedFileName(
                            handle: handle,
                            index: index + 1,
                            ext: ext
                        ),
                        sourcePostURL: postURL,
                        index: index
                    )
                )
            }
        }

        if assets.isEmpty {
            throw SocialPostParserError.emptyMedia
        }
        return assets
    }

    private static func screenName(from root: [String: Any]) -> String? {
        if let user = root["user"] as? [String: Any] {
            if let name = user["screen_name"] as? String { return name }
            if let name = user["screenName"] as? String { return name }
        }
        if let name = root["user_screen_name"] as? String { return name }
        return nil
    }

    private static func mediaDetails(from root: [String: Any]) -> [[String: Any]] {
        if let details = root["mediaDetails"] as? [[String: Any]] {
            return details
        }
        if let photos = root["photos"] as? [[String: Any]] {
            return photos.map { photo in
                var copy = photo
                if copy["media_url_https"] == nil, let url = photo["url"] {
                    copy["media_url_https"] = url
                }
                return copy
            }
        }
        if let video = root["video"] as? [String: Any] {
            return [video]
        }
        return []
    }

    private static func bestVideoVariant(in media: [String: Any]) -> URL? {
        let info = media["video_info"] as? [String: Any]
            ?? media["videoInfo"] as? [String: Any]
        guard let variants = info?["variants"] as? [[String: Any]] else {
            // Some syndication payloads nest variants under `video.variants`
            if let variants = media["variants"] as? [[String: Any]] {
                return pickMP4(variants)
            }
            return nil
        }
        return pickMP4(variants)
    }

    private static func pickMP4(_ variants: [[String: Any]]) -> URL? {
        let mp4 = variants.compactMap { variant -> (Int, URL)? in
            let type = (variant["content_type"] as? String) ?? (variant["type"] as? String) ?? ""
            guard type.contains("mp4") || ((variant["url"] as? String)?.contains(".mp4") == true) else {
                return nil
            }
            guard let raw = variant["url"] as? String, let url = URL(string: raw) else { return nil }
            let bitrate = variant["bitrate"] as? Int ?? 0
            return (bitrate, url)
        }
        return mp4.max(by: { $0.0 < $1.0 })?.1
    }

    private static func imageURL(in media: [String: Any]) -> URL? {
        let keys = ["media_url_https", "media_url", "url"]
        for key in keys {
            if let raw = media[key] as? String,
               let url = URL(string: raw),
               !raw.contains(".mp4") {
                return url
            }
        }
        return nil
    }

    // MARK: - Webpage fallback (og tags)

    private static func extractViaWebpage(
        tweetID: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        guard let pageURL = URL(string: "https://x.com/i/status/\(tweetID)") else {
            throw SocialPostParserError.parseFailed("Bad status URL")
        }
        return try await SocialHTML.extractFromPage(
            pageURL,
            handle: handleHint,
            postURL: postURL,
            urlFilter: { !$0.absoluteString.contains("profile_images") }
        )
    }

    // MARK: - Token (exact JS Number#toString(36) via JavaScriptCore)

    /// `((Number(id) / 1e15) * Math.PI).toString(36).replace(/(0+|\\.)/g, '')`
    static func syndicationToken(for tweetID: String) -> String {
        guard tweetID.allSatisfy(\.isNumber), !tweetID.isEmpty else { return "" }
        let context = JSContext()
        let script = """
        ((Number('\(tweetID)') / 1e15) * Math.PI).toString(36).replace(/(0+|\\.)/g, '')
        """
        return context?.evaluateScript(script)?.toString() ?? ""
    }
}
