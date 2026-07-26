import Foundation

/// Shared HTML / og-tag helpers for social extractors.
enum SocialHTML {
    static func decodeEntities(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\/", with: "/")
    }

    static func metaContent(property: String, in html: String) -> String? {
        let patterns = [
            #"<meta[^>]+property="\#(property)"[^>]+content="([^"]+)""#,
            #"<meta[^>]+content="([^"]+)"[^>]+property="\#(property)""#,
            #"<meta[^>]+name="\#(property)"[^>]+content="([^"]+)""#,
            #"<meta[^>]+content="([^"]+)"[^>]+name="\#(property)""#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, range: range),
               match.numberOfRanges > 1,
               let capture = Range(match.range(at: 1), in: html) {
                return decodeEntities(String(html[capture]))
            }
        }
        return nil
    }

    static func matchURLs(patterns: [String], in html: String) -> [URL] {
        var result: [URL] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            for match in regex.matches(in: html, range: range) {
                guard match.numberOfRanges > 1,
                      let capture = Range(match.range(at: 1), in: html) else { continue }
                let raw = decodeEntities(String(html[capture]))
                if let url = URL(string: raw) {
                    result.append(url)
                }
            }
        }
        return result
    }

    static func dedupe(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            let key = url.absoluteString
            if seen.insert(key).inserted {
                result.append(url)
            }
        }
        return result
    }

    static func kind(for url: URL) -> MediaKind {
        if let kind = MediaExtensions.kind(for: url) { return kind }
        let path = url.path.lowercased()
        if path.contains(".mp4") || path.contains(".m4v") || path.contains(".mov") { return .video }
        if path.contains(".gif") { return .gif }
        return .image
    }

    static func fileExtension(for url: URL, kind: MediaKind) -> String {
        let ext = url.pathExtension.lowercased()
        if !ext.isEmpty, ext.count <= 5 {
            return ext == "jpeg" ? "jpg" : ext
        }
        switch kind {
        case .video: return "mp4"
        case .gif: return "gif"
        case .image: return "jpg"
        }
    }

    /// `handle-n.ext` — falls back to `media-n` when author is unknown.
    static func suggestedFileName(
        handle: String?,
        index: Int,
        ext: String
    ) -> String {
        var cleaned = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        if cleaned == "jpeg" { cleaned = "jpg" }
        if cleaned.isEmpty { cleaned = "jpg" }
        let author = sanitizeToken(handle) ?? "media"
        return "\(author)-\(index).\(cleaned)"
    }

    static func sanitizeToken(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("@") { s.removeFirst() }
        s = s.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let filtered = String(s.unicodeScalars.filter { allowed.contains($0) })
        return filtered.isEmpty ? nil : filtered
    }

    static func makeAssets(
        from urls: [URL],
        handle: String? = nil,
        postURL: URL,
        referer: URL? = nil
    ) -> [RemoteMediaAsset] {
        let unique = dedupe(urls)
        return unique.enumerated().map { index, url in
            let mediaKind = kind(for: url)
            let ext = fileExtension(for: url, kind: mediaKind)
            return RemoteMediaAsset(
                downloadURL: url,
                kind: mediaKind,
                suggestedFileName: suggestedFileName(
                    handle: handle,
                    index: index + 1,
                    ext: ext
                ),
                sourcePostURL: postURL,
                index: index,
                referer: referer
            )
        }
    }

    static func ogMediaURLs(in html: String) -> [URL] {
        var urls: [URL] = []
        for key in ["og:video", "og:video:url", "og:video:secure_url", "twitter:player:stream"] {
            if let raw = metaContent(property: key, in: html), let url = URL(string: raw) {
                urls.append(url)
            }
        }
        for key in ["og:image", "og:image:url", "og:image:secure_url", "twitter:image"] {
            if let raw = metaContent(property: key, in: html),
               let url = URL(string: raw),
               !raw.contains("profile") {
                urls.append(url)
            }
        }
        return dedupe(urls)
    }

    /// og tags + optional regex URLs → assets. Throws `emptyMedia` when nothing usable.
    static func assetsFromHTML(
        _ html: String,
        patterns: [String] = [],
        handle: String? = nil,
        postURL: URL,
        referer: URL? = nil,
        urlFilter: ((URL) -> Bool)? = nil,
        sortURLs: ((inout [URL]) -> Void)? = nil
    ) throws -> [RemoteMediaAsset] {
        var urls = ogMediaURLs(in: html)
        if !patterns.isEmpty {
            urls.append(contentsOf: matchURLs(patterns: patterns, in: html))
        }
        if let urlFilter {
            urls = urls.filter(urlFilter)
        }
        sortURLs?(&urls)
        let assets = makeAssets(
            from: urls,
            handle: handle,
            postURL: postURL,
            referer: referer
        )
        guard !assets.isEmpty else { throw SocialPostParserError.emptyMedia }
        return assets
    }

    /// GET page → decode HTML → `assetsFromHTML`. Shared scraper for Threads/Tumblr/Pinterest/X fallbacks.
    static func extractFromPage(
        _ url: URL,
        userAgent: String = SocialHTTP.browserUserAgent,
        extraHeaders: [String: String] = [:],
        useCookieSession: Bool = false,
        patterns: [String] = [],
        handle: String? = nil,
        referer: URL? = nil,
        postURL: URL? = nil,
        urlFilter: ((URL) -> Bool)? = nil,
        sortURLs: ((inout [URL]) -> Void)? = nil,
        validateHTML: ((String) throws -> Void)? = nil
    ) async throws -> [RemoteMediaAsset] {
        let (data, response) = try await SocialHTTP.get(
            url,
            userAgent: userAgent,
            extraHeaders: extraHeaders,
            useCookieSession: useCookieSession
        )
        guard (200..<300).contains(response.statusCode) else {
            throw SocialPostParserError.httpStatus(response.statusCode)
        }
        let html = decodeEntities(String(decoding: data, as: UTF8.self))
        try validateHTML?(html)
        return try assetsFromHTML(
            html,
            patterns: patterns,
            handle: handle,
            postURL: postURL ?? url,
            referer: referer,
            urlFilter: urlFilter,
            sortURLs: sortURLs
        )
    }
}
