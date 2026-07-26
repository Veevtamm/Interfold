import Foundation

/// Instagram product / GraphQL item → `RemoteMediaAsset` list.
enum InstagramProductJSON {
        static func assets(
        fromProductItem item: [String: Any],
        postURL: URL,
        handleHint: String?
    ) -> [RemoteMediaAsset] {
        let carousel = item["carousel_media"] as? [[String: Any]]
        let pieces = carousel?.isEmpty == false ? carousel! : [item]
        let handle = ownerUsername(from: item) ?? handleHint ?? InstagramMediaExtractor.username(from: postURL)

        var result: [RemoteMediaAsset] = []
        for (index, piece) in pieces.enumerated() {
            if let videoURL = bestVideoURL(in: piece) {
                result.append(
                    RemoteMediaAsset(
                        downloadURL: videoURL,
                        kind: .video,
                        suggestedFileName: SocialHTML.suggestedFileName(
                            handle: handle,
                            index: index + 1,
                            ext: "mp4"
                        ),
                        sourcePostURL: postURL,
                        index: index,
                        referer: URL(string: "https://www.instagram.com/")
                    )
                )
                continue
            }

            if let imageURL = bestImageURL(in: piece) {
                let kind = SocialHTML.kind(for: imageURL)
                let ext = SocialHTML.fileExtension(for: imageURL, kind: kind)
                result.append(
                    RemoteMediaAsset(
                        downloadURL: imageURL,
                        kind: kind,
                        suggestedFileName: SocialHTML.suggestedFileName(
                            handle: handle,
                            index: index + 1,
                            ext: ext
                        ),
                        sourcePostURL: postURL,
                        index: index,
                        referer: URL(string: "https://www.instagram.com/")
                    )
                )
            }
        }
        return result
    }

    private static func ownerUsername(from item: [String: Any]) -> String? {
        if let user = item["user"] as? [String: Any],
           let username = user["username"] as? String {
            return username
        }
        if let owner = item["owner"] as? [String: Any],
           let username = owner["username"] as? String {
            return username
        }
        return nil
    }

    private static func bestVideoURL(in item: [String: Any]) -> URL? {
        guard let versions = item["video_versions"] as? [[String: Any]] else { return nil }
        let ranked = versions.compactMap { version -> (Int, URL)? in
            guard let raw = version["url"] as? String,
                  let url = URL(string: SocialHTML.decodeEntities(raw)) else { return nil }
            let width = version["width"] as? Int ?? 0
            let height = version["height"] as? Int ?? 0
            let area = width * height
            let score = area > 0 ? area : InstagramCDNScraper.cdnQualityScore(raw)
            return (score, url)
        }
        return ranked.max(by: { $0.0 < $1.0 })?.1
    }

    private static func bestImageURL(in item: [String: Any]) -> URL? {
        if let versions = item["image_versions2"] as? [String: Any],
           let candidates = versions["candidates"] as? [[String: Any]] {
            let ranked = candidates.compactMap { candidate -> (Int, URL)? in
                guard let raw = candidate["url"] as? String,
                      let url = URL(string: SocialHTML.decodeEntities(raw)) else { return nil }
                let width = candidate["width"] as? Int ?? 0
                let height = candidate["height"] as? Int ?? 0
                let area = width * height
                // Prefer largest pixel area; when missing (GraphQL), use CDN URL quality.
                // Within same ballpark, jpg/png beat webp via cdnQualityScore.
                let score = (area > 0 ? area * 10 : 0) + InstagramCDNScraper.cdnQualityScore(raw)
                return (score, url)
            }
            if let best = ranked.max(by: { $0.0 < $1.0 })?.1 {
                return best
            }
        }
        if let raw = item["display_url"] as? String ?? item["display_uri"] as? String,
           let url = URL(string: SocialHTML.decodeEntities(raw)) {
            return url
        }
        return nil
    }

}
