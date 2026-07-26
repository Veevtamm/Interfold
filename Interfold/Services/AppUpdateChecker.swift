import AppKit
import Foundation

/// Manual update check against GitHub Releases (no Sparkle / notarization).
enum AppUpdateChecker {
    static let githubRepo = "Veevtamm/Interfold"

    static var latestReleasePageURL: URL {
        URL(string: "https://github.com/\(githubRepo)/releases/latest")!
    }

    private static var latestReleaseAPIURL: URL {
        URL(string: "https://api.github.com/repos/\(githubRepo)/releases/latest")!
    }

    enum CheckResult: Equatable {
        case upToDate(current: String)
        case updateAvailable(current: String, latest: String, releaseURL: URL)
        case failed
    }

    static var currentMarketingVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
    }

    static func check() async -> CheckResult {
        let current = currentMarketingVersion
        var request = URLRequest(url: latestReleaseAPIURL)
        request.setValue("Interfold", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return .failed
            }

            let payload = try JSONDecoder().decode(GitHubLatestRelease.self, from: data)
            let latest = normalizeVersion(payload.tagName)
            let currentNormalized = normalizeVersion(current)
            let releaseURL = URL(string: payload.htmlURL) ?? latestReleasePageURL

            if compareVersions(currentNormalized, latest) == .orderedAscending {
                return .updateAvailable(current: currentNormalized, latest: latest, releaseURL: releaseURL)
            }
            return .upToDate(current: currentNormalized)
        } catch {
            return .failed
        }
    }

    static func openReleasesPage() {
        NSWorkspace.shared.open(latestReleasePageURL)
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    /// Strips a leading `v` / `V` and trims whitespace.
    static func normalizeVersion(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.first == "v" || trimmed.first == "V" {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    /// Numeric dotted compare: `0.6.0` < `0.7`, missing segments treated as `0`.
    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(left.count, right.count)
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a < b { return .orderedAscending }
            if a > b { return .orderedDescending }
        }
        return .orderedSame
    }
}

private struct GitHubLatestRelease: Decodable {
    let tagName: String
    let htmlURL: String

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }
}
