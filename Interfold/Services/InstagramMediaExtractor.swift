import Foundation

enum InstagramMediaExtractor {
    private static let shortcodeAlphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    private static let postPathRegex = try! NSRegularExpression(
        pattern: #"instagram\.com/(?:[^/?#]+/)?(?:p|tv|reel|reels)/(?<code>[A-Za-z0-9_-]+)"#,
        options: [.caseInsensitive]
    )

    private static let usernamePathRegex = try! NSRegularExpression(
        pattern: #"instagram\.com/(?<user>[A-Za-z0-9._]+)/(?:p|tv|reel|reels)/"#,
        options: [.caseInsensitive]
    )

    static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "instagram.com" || host.hasSuffix(".instagram.com")
    }

    static func extract(from url: URL) async throws -> [RemoteMediaAsset] {
        guard let shortcode = shortcode(from: url) else {
            throw SocialPostParserError.missingPostID
        }

        let handleHint = username(from: url)
        let canonical = URL(string: "https://www.instagram.com/p/\(shortcode)/")!

        // Prefer GraphQL (full carousel). Fall through only on soft failure / empty;
        // hard missingPostID already thrown above.
        let strategies: [() async throws -> [RemoteMediaAsset]] = [
            { try await extractViaGraphQL(shortcode: shortcode, postURL: canonical, handleHint: handleHint) },
            { try await extractViaEmbed(shortcode: shortcode, postURL: canonical, handleHint: handleHint) },
            { try await extractViaWebpage(shortcode: shortcode, postURL: canonical, handleHint: handleHint) },
            { try await extractViaMobileAPI(shortcode: shortcode, postURL: canonical, handleHint: handleHint) },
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

    // MARK: - URL helpers

    static func shortcode(from url: URL) -> String? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = postPathRegex.firstMatch(in: value, range: range),
              let codeRange = Range(match.range(withName: "code"), in: value) else {
            return nil
        }
        return String(value[codeRange])
    }

    static func username(from url: URL) -> String? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = usernamePathRegex.firstMatch(in: value, range: range),
              let userRange = Range(match.range(withName: "user"), in: value) else {
            return nil
        }
        let user = String(value[userRange])
        let reserved: Set<String> = ["p", "tv", "reel", "reels", "stories", "explore", "accounts"]
        return reserved.contains(user.lowercased()) ? nil : user
    }

    static func mediaID(from shortcode: String) -> String {
        var id: UInt64 = 0
        for character in shortcode {
            guard let index = shortcodeAlphabet.firstIndex(of: character) else { continue }
            id = id &* 64 &+ UInt64(shortcodeAlphabet.distance(from: shortcodeAlphabet.startIndex, to: index))
        }
        return String(id)
    }

    // MARK: - Strategies

    /// Instagram web GraphQL used by logged-out desktop (same family as yt-dlp).
    private static let graphQLDocID = "27130156389949648"

    private static func extractViaGraphQL(
        shortcode: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        let pk = mediaID(from: shortcode)
        let homeURL = URL(string: "https://www.instagram.com/")!

        let (homeData, homeResponse) = try await SocialHTTP.get(
            homeURL,
            useCookieSession: true
        )
        guard (200..<300).contains(homeResponse.statusCode) else {
            throw SocialPostParserError.httpStatus(homeResponse.statusCode)
        }

        let homeHTML = String(decoding: homeData, as: UTF8.self)
        guard let lsd = lsdToken(in: homeHTML) else {
            throw SocialPostParserError.parseFailed("Missing LSD token")
        }
        let csrf = SocialHTTP.cookieValue("csrftoken", for: homeURL)
            ?? csrfToken(in: homeHTML)
            ?? ""

        guard let endpoint = URL(string: "https://www.instagram.com/api/graphql") else {
            throw SocialPostParserError.parseFailed("Bad GraphQL URL")
        }

        let variables = "{\"media_id\":\"\(pk)\"}"
        let (data, response) = try await SocialHTTP.postForm(
            endpoint,
            fields: [
                "lsd": lsd,
                "fb_api_caller_class": "RelayModern",
                "fb_api_req_friendly_name": "PolarisLoggedOutDesktopWWWPostRootContentQuery",
                "server_timestamps": "true",
                "variables": variables,
                "doc_id": graphQLDocID,
            ],
            extraHeaders: [
                "X-IG-App-ID": SocialHTTP.instagramAppID,
                "X-ASBD-ID": "359341",
                "X-CSRFToken": csrf,
                "X-FB-LSD": lsd,
                "X-FB-Friendly-Name": "PolarisLoggedOutDesktopWWWPostRootContentQuery",
                "X-Requested-With": "XMLHttpRequest",
                "Origin": "https://www.instagram.com",
                "Referer": postURL.absoluteString,
            ],
            useCookieSession: true
        )

        guard (200..<300).contains(response.statusCode) else {
            throw SocialPostParserError.httpStatus(response.statusCode)
        }
        guard isJSONObject(data) else {
            throw SocialPostParserError.parseFailed("GraphQL returned non-JSON")
        }

        let json = try SocialHTTP.jsonObject(from: data)
        guard let root = json as? [String: Any],
              let dataNode = root["data"] as? [String: Any],
              let media = dataNode["xig_polaris_media"] as? [String: Any] else {
            throw SocialPostParserError.emptyMedia
        }

        let product = (media["if_not_gated_logged_out"] as? [String: Any]) ?? media
        let assets = InstagramProductJSON.assets(
            fromProductItem: product,
            postURL: postURL,
            handleHint: handleHint
        )
        guard !assets.isEmpty else {
            throw SocialPostParserError.emptyMedia
        }
        return assets
    }

    private static func lsdToken(in html: String) -> String? {
        let patterns = [
            #"LSD",\[\],\{"token":"([^"]+)""#,
            #""l"\s*:\s*"([^"]+)""#,
            #"name="lsd"\s+value="([^"]+)""#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, range: range),
               match.numberOfRanges > 1,
               let capture = Range(match.range(at: 1), in: html) {
                return String(html[capture])
            }
        }
        return nil
    }

    private static func csrfToken(in html: String) -> String? {
        let patterns = [
            #""csrf_token":"([^"]+)""#,
            #"csrftoken=([^;,"\s]+)"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, range: range),
               match.numberOfRanges > 1,
               let capture = Range(match.range(at: 1), in: html) {
                return String(html[capture])
            }
        }
        return nil
    }

    private static func extractViaMobileAPI(
        shortcode: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        let pk = mediaID(from: shortcode)
        return try await fetchProductAssets(
            mediaPK: pk,
            shortcode: shortcode,
            postURL: postURL,
            handleHint: handleHint
        )
    }

    private static func extractViaEmbed(
        shortcode: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        guard let embedURL = URL(string: "https://www.instagram.com/p/\(shortcode)/embed/captioned/") else {
            throw SocialPostParserError.parseFailed("Bad embed URL")
        }

        let (data, response) = try await SocialHTTP.get(
            embedURL,
            extraHeaders: ["Referer": "https://www.instagram.com/"]
        )
        guard (200..<300).contains(response.statusCode) else {
            throw SocialPostParserError.httpStatus(response.statusCode)
        }

        let html = SocialHTML.decodeEntities(String(decoding: data, as: UTF8.self))
        if html.localizedCaseInsensitiveContains("Page Not Found") {
            throw SocialPostParserError.unavailable
        }
        if html.contains("/accounts/login"), !html.contains("scontent") {
            throw SocialPostParserError.unavailable
        }

        // 1) Prefer full product JSON via media/info for slide pks found on CDN URLs.
        let pagePKs = InstagramCDNScraper.mediaPKs(in: html)
        var fromAPI: [RemoteMediaAsset] = []
        var seenURL = Set<String>()

        // Parent shortcode pk first (works for single-image / some carousels).
        let parentPK = mediaID(from: shortcode)
        let orderedPKs = [parentPK] + pagePKs.filter { $0 != parentPK }

        for pk in orderedPKs.prefix(8) {
            guard let piece = try? await fetchProductAssets(
                mediaPK: pk,
                shortcode: shortcode,
                postURL: postURL,
                handleHint: handleHint
            ) else {
                continue
            }
            // Parent/carousel payload with multiple slides — take it as the full post.
            if piece.count > 1 {
                return piece
            }
            for asset in piece where seenURL.insert(asset.downloadURL.absoluteString).inserted {
                fromAPI.append(asset)
            }
        }

        // If API filled every scraped slide, use that (full resolution).
        let scraped = InstagramCDNScraper.bestCDNMediaURLs(in: html)
        if !fromAPI.isEmpty, fromAPI.count >= scraped.count, scraped.count > 0 {
            return reindex(fromAPI, postURL: postURL, handle: handleHint)
        }

        // 2) Fallback: scrape scontent CDN URLs from embed HTML (best size per slide).
        if !scraped.isEmpty {
            return SocialHTML.makeAssets(
                from: scraped,
                handle: handleHint,
                postURL: postURL,
                referer: URL(string: "https://www.instagram.com/")
            )
        }

        if !fromAPI.isEmpty {
            return reindex(fromAPI, postURL: postURL, handle: handleHint)
        }

        throw SocialPostParserError.emptyMedia
    }

    private static func extractViaWebpage(
        shortcode: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        let (data, response) = try await SocialHTTP.get(
            postURL,
            extraHeaders: ["Referer": "https://www.instagram.com/"]
        )

        if (300..<400).contains(response.statusCode),
           let location = response.value(forHTTPHeaderField: "Location"),
           location.contains("/accounts/login") {
            throw SocialPostParserError.unavailable
        }
        guard (200..<300).contains(response.statusCode) else {
            throw SocialPostParserError.httpStatus(response.statusCode)
        }

        let html = SocialHTML.decodeEntities(String(decoding: data, as: UTF8.self))
        if html.contains("/accounts/login"), !html.contains("scontent") {
            throw SocialPostParserError.unavailable
        }

        // Try product API for pks embedded in the page first.
        for pk in InstagramCDNScraper.mediaPKs(in: html) {
            if let assets = try? await fetchProductAssets(
                mediaPK: pk,
                shortcode: shortcode,
                postURL: postURL,
                handleHint: handleHint
            ),
               !assets.isEmpty {
                return assets
            }
        }

        var urls: [URL] = InstagramCDNScraper.bestCDNMediaURLs(in: html)

        if let ogVideo = SocialHTML.metaContent(property: "og:video", in: html)
            ?? SocialHTML.metaContent(property: "og:video:secure_url", in: html),
           let url = URL(string: ogVideo) {
            urls.insert(url, at: 0)
        }

        urls.append(contentsOf: jsonStringURLs(named: "video_url", in: html))
        urls.append(contentsOf: jsonStringURLs(named: "display_url", in: html))

        if urls.isEmpty, let ogImage = SocialHTML.metaContent(property: "og:image", in: html),
           let url = URL(string: ogImage),
           !url.absoluteString.contains("s150x150") {
            urls.append(url)
        }

        urls = SocialHTML.dedupe(urls)
        guard !urls.isEmpty else { throw SocialPostParserError.emptyMedia }
        return SocialHTML.makeAssets(
            from: urls,
            handle: handleHint,
            postURL: postURL,
            referer: URL(string: "https://www.instagram.com/")
        )
    }

    /// `GET i.instagram.com/api/v1/media/{pk}/info/` — only accepts real JSON payloads.
    private static func fetchProductAssets(
        mediaPK: String,
        shortcode: String,
        postURL: URL,
        handleHint: String?
    ) async throws -> [RemoteMediaAsset] {
        guard let endpoint = URL(string: "https://i.instagram.com/api/v1/media/\(mediaPK)/info/") else {
            throw SocialPostParserError.parseFailed("Bad media id")
        }

        let (data, response) = try await SocialHTTP.get(
            endpoint,
            extraHeaders: [
                "X-IG-App-ID": SocialHTTP.instagramAppID,
                "X-ASBD-ID": "359341",
                "X-IG-WWW-Claim": "0",
                "Origin": "https://www.instagram.com",
                "Referer": "https://www.instagram.com/",
                "Accept": "*/*",
            ]
        )

        if response.statusCode == 401 || response.statusCode == 403 || response.statusCode == 404 {
            throw SocialPostParserError.unavailable
        }
        guard (200..<300).contains(response.statusCode) else {
            throw SocialPostParserError.httpStatus(response.statusCode)
        }
        guard isJSONObject(data) else {
            throw SocialPostParserError.parseFailed("media/info returned non-JSON")
        }

        let json = try SocialHTTP.jsonObject(from: data)
        guard let root = json as? [String: Any],
              let items = root["items"] as? [[String: Any]],
              let item = items.first else {
            throw SocialPostParserError.emptyMedia
        }

        return InstagramProductJSON.assets(
            fromProductItem: item,
            postURL: postURL,
            handleHint: handleHint
        )
    }

    // MARK: - Asset helpers

    private static func reindex(
        _ assets: [RemoteMediaAsset],
        postURL: URL,
        handle: String?
    ) -> [RemoteMediaAsset] {
        let resolvedHandle = handle ?? username(from: postURL)
        return assets.enumerated().map { index, asset in
            let ext = SocialHTML.fileExtension(for: asset.downloadURL, kind: asset.kind)
            return RemoteMediaAsset(
                downloadURL: asset.downloadURL,
                kind: asset.kind,
                suggestedFileName: SocialHTML.suggestedFileName(
                    handle: resolvedHandle,
                    index: index + 1,
                    ext: ext
                ),
                sourcePostURL: postURL,
                index: index,
                referer: asset.referer
            )
        }
    }

    private static func jsonStringURLs(named key: String, in html: String) -> [URL] {
        let pattern = #""\#(key)"\s*:\s*"([^"]+)""#
        return SocialHTML.matchURLs(patterns: [pattern], in: html)
    }

    private static func isJSONObject(_ data: Data) -> Bool {
        var index = data.startIndex
        while index < data.endIndex, (0x09...0x0D).contains(data[index]) || data[index] == 0x20 {
            index = data.index(after: index)
        }
        guard index < data.endIndex else { return false }
        return data[index] == UInt8(ascii: "{") || data[index] == UInt8(ascii: "[")
    }
}
