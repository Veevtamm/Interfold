import Foundation

/// Instagram HTML / CDN URL scraping helpers.
enum InstagramCDNScraper {

    /// Feed/post media path, e.g. `t51.82787-15/7528…_n.webp` (not profile `…-19`).
    private static let postMediaPathRegex = try! NSRegularExpression(
        pattern: #"t51\.\d+-15/(?<id>\d+_\d+_\d+_n)\.(?<ext>webp|jpg|jpeg|png|mp4)"#,
        options: [.caseInsensitive]
    )

    private static let scontentURLRegex = try! NSRegularExpression(
        pattern: #"https://scontent[^"\\\s<>]+"#,
        options: [.caseInsensitive]
    )

    private static let cacheKeyRegex = try! NSRegularExpression(
        pattern: #"ig_cache_key=(?<key>[A-Za-z0-9_%+=]+)"#,
        options: []
    )

        /// Best available CDN URL per post-media id (`…-15/ID_n.ext`), skipping avatars and tiny thumbs when possible.
    static func bestCDNMediaURLs(in html: String) -> [URL] {
        let range = NSRange(html.startIndex..., in: html)
        var bestByID: [String: (score: Int, url: URL)] = [:]
        var order: [String] = []

        for match in scontentURLRegex.matches(in: html, range: range) {
            guard let capture = Range(match.range, in: html) else { continue }
            let raw = SocialHTML.decodeEntities(String(html[capture]))
            guard let url = URL(string: raw) else { continue }
            guard let pathMatch = postMediaPathRegex.firstMatch(
                in: raw,
                range: NSRange(raw.startIndex..., in: raw)
            ),
                let idRange = Range(pathMatch.range(withName: "id"), in: raw)
            else {
                continue
            }

            // Skip obvious avatar / tiny placeholders.
            if raw.contains("s100x100") || raw.contains("s150x150") { continue }

            let mediaID = String(raw[idRange])
            let score = cdnQualityScore(raw)
            if bestByID[mediaID] == nil {
                order.append(mediaID)
                bestByID[mediaID] = (score, url)
            } else if score > bestByID[mediaID]!.score {
                bestByID[mediaID] = (score, url)
            }
        }

        return order.compactMap { bestByID[$0]?.url }
    }

    static func cdnQualityScore(_ url: String) -> Int {
        var score = 0
        let lower = url.lowercased()
        if lower.contains(".mp4") { score += 50_000 }
        // Prefer container formats closer to upload originals when sizes are equal.
        if lower.contains(".jpg") || lower.contains(".jpeg") { score += 8_000 }
        else if lower.contains(".png") { score += 7_500 }
        else if lower.contains(".webp") { score += 1_000 }
        // Unsigned / original usually has no `stp=` resize.
        if !lower.contains("stp=") { score += 20_000 }
        let sizes = [1440, 1080, 720, 640, 480, 320, 240]
        for size in sizes {
            if lower.contains("s\(size)x\(size)") {
                score += size
                break
            }
        }
        return score
    }

    /// Media PKs from `ig_cache_key` on post media CDN URLs only (`t51.*-15`, not avatars/sidebar noise).
    static func mediaPKs(in html: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()

        func append(_ pk: String) {
            guard !pk.isEmpty, seen.insert(pk).inserted else { return }
            result.append(pk)
        }

        let range = NSRange(html.startIndex..., in: html)
        for match in scontentURLRegex.matches(in: html, range: range) {
            guard let capture = Range(match.range, in: html) else { continue }
            let raw = SocialHTML.decodeEntities(String(html[capture]))
            guard postMediaPathRegex.firstMatch(
                in: raw,
                range: NSRange(raw.startIndex..., in: raw)
            ) != nil else {
                continue
            }
            guard let keyMatch = cacheKeyRegex.firstMatch(
                in: raw,
                range: NSRange(raw.startIndex..., in: raw)
            ),
                let keyRange = Range(keyMatch.range(withName: "key"), in: raw)
            else {
                continue
            }
            let key = String(raw[keyRange])
                .removingPercentEncoding?
                .replacingOccurrences(of: "%3D", with: "=")
                ?? String(raw[keyRange])
            if let pk = decodeCacheKey(key) {
                append(pk)
            }
        }

        return result
    }

    private static func decodeCacheKey(_ key: String) -> String? {
        // Keys look like `Mzk0NDY3NzU0Nz…` (base64 of decimal pk) or `pk:filename`.
        let cleaned = key.split(separator: ":").first.map(String.init) ?? key
        var encoded = cleaned
        let pad = (4 - encoded.count % 4) % 4
        if pad > 0 { encoded += String(repeating: "=", count: pad) }
        guard let data = Data(base64Encoded: encoded),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let digits = text.prefix(while: { $0.isNumber })
        guard !digits.isEmpty else { return nil }
        return String(digits)
    }

}
