import Foundation

enum PinterestMediaExtractor {
    private static let pinIDRegex = try! NSRegularExpression(
        pattern: #"pinterest\.[^/]+/pin/(?<id>\d+)"#,
        options: [.caseInsensitive]
    )

    static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "pin.it"
            || host.contains("pinterest.")
            || host.hasSuffix(".pinterest.com")
    }

    static func extract(from url: URL) async throws -> [RemoteMediaAsset] {
        let resolved = try await resolvePinURL(url)
        guard let pinID = pinID(from: resolved) else {
            throw SocialPostParserError.missingPostID
        }
        let canonical = URL(string: "https://www.pinterest.com/pin/\(pinID)/")!

        if let assets = try? await extractViaWidgetAPI(pinID: pinID, postURL: canonical), !assets.isEmpty {
            return assets
        }
        if let assets = try? await extractViaWebpage(postURL: canonical), !assets.isEmpty {
            return assets
        }
        throw SocialPostParserError.unavailable
    }

    // MARK: - Resolve pin.it short links

    private static func resolvePinURL(_ url: URL) async throws -> URL {
        guard url.host?.lowercased() == "pin.it" else { return url }
        let (data, response) = try await SocialHTTP.get(url, allowRedirects: true)
        if let final = response.url, pinID(from: final) != nil {
            return final
        }
        // Sometimes body has redirect meta / JSON
        let html = String(decoding: data, as: UTF8.self)
        if let match = SocialHTML.matchURLs(
            patterns: [#"https://www\.pinterest\.[^"']+/pin/\d+/?"#],
            in: html
        ).first {
            return match
        }
        return response.url ?? url
    }

    static func pinID(from url: URL) -> String? {
        let value = url.absoluteString
        let range = NSRange(value.startIndex..., in: value)
        guard let match = pinIDRegex.firstMatch(in: value, range: range),
              let idRange = Range(match.range(withName: "id"), in: value) else {
            return nil
        }
        return String(value[idRange])
    }

    // MARK: - Widget API

    private static func extractViaWidgetAPI(pinID: String, postURL: URL) async throws -> [RemoteMediaAsset] {
        var components = URLComponents(string: "https://api.pinterest.com/v3/pidgets/pins/info/")!
        components.queryItems = [
            URLQueryItem(name: "pin_ids", value: pinID),
            URLQueryItem(name: "base_scheme", value: "https"),
        ]
        guard let endpoint = components.url else {
            throw SocialPostParserError.parseFailed("Bad Pinterest API URL")
        }

        let (data, response) = try await SocialHTTP.get(endpoint)
        guard (200..<300).contains(response.statusCode) else {
            throw SocialPostParserError.httpStatus(response.statusCode)
        }

        let json = try SocialHTTP.jsonObject(from: data)
        guard let root = json as? [String: Any],
              let dataArr = root["data"] as? [[String: Any]],
              let pin = dataArr.first else {
            throw SocialPostParserError.emptyMedia
        }

        var urls: [URL] = []
        if let images = pin["images"] as? [String: Any] {
            // Prefer originals / largest
            let preferredKeys = ["orig", "originals", "736x", "564x", "474x", "236x"]
            for key in preferredKeys {
                if let entry = images[key] as? [String: Any],
                   let raw = entry["url"] as? String,
                   let url = URL(string: SocialHTML.decodeEntities(raw)) {
                    urls.append(url)
                    break
                }
            }
            if urls.isEmpty {
                for (_, value) in images {
                    guard let entry = value as? [String: Any],
                          let raw = entry["url"] as? String,
                          let url = URL(string: SocialHTML.decodeEntities(raw)) else { continue }
                    urls.append(url)
                }
            }
        }

        if let videos = pin["videos"] as? [String: Any],
           let videoList = videos["video_list"] as? [String: Any] {
            let ranked = videoList.values.compactMap { value -> (Int, URL)? in
                guard let entry = value as? [String: Any],
                      let raw = entry["url"] as? String,
                      let url = URL(string: SocialHTML.decodeEntities(raw)) else { return nil }
                let w = entry["width"] as? Int ?? 0
                let h = entry["height"] as? Int ?? 0
                return (w * h, url)
            }
            if let best = ranked.max(by: { $0.0 < $1.0 })?.1 {
                urls.insert(best, at: 0)
            }
        }

        let pinner = (pin["pinner"] as? [String: Any])?["username"] as? String
        let assets = SocialHTML.makeAssets(
            from: urls,
            handle: pinner,
            postURL: postURL,
            referer: URL(string: "https://www.pinterest.com/")
        )
        guard !assets.isEmpty else { throw SocialPostParserError.emptyMedia }
        return assets
    }

    // MARK: - Webpage scrape

    private static func extractViaWebpage(postURL: URL) async throws -> [RemoteMediaAsset] {
        try await SocialHTML.extractFromPage(
            postURL,
            extraHeaders: ["Referer": "https://www.pinterest.com/"],
            patterns: [
                #""url"\s*:\s*"(https://i\.pinimg\.com/originals/[^"]+)""#,
                #""url"\s*:\s*"(https://i\.pinimg\.com/[^"]+)""#,
                #"(https://v1\.pinimg\.com/videos/[^"'\s]+)"#,
            ],
            referer: URL(string: "https://www.pinterest.com/"),
            sortURLs: { urls in
                urls.sort { a, b in
                    let ao = a.absoluteString.contains("/originals/")
                    let bo = b.absoluteString.contains("/originals/")
                    if ao != bo { return ao && !bo }
                    return false
                }
            }
        )
    }
}
