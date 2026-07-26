import Foundation

struct RecentFolderRecord: Codable, Equatable, Identifiable {
    /// Stable identity for list rows (`standardizedFileURL.path`).
    var path: String
    var bookmark: Data
    var name: String
    var mediaCount: Int

    var id: String { path }
}

enum BookmarkStore {
    private static let key = "folderBookmark"
    private static let recentKey = "recentFolders"
    private static let maxRecent = 12

    static func save(_ data: Data) {
        UserDefaults.standard.set(data, forKey: key)
    }

    static func load() -> Data? {
        UserDefaults.standard.data(forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func resolve(_ data: Data) -> (url: URL, isStale: Bool)? {
        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            return (url, isStale)
        } catch {
            return nil
        }
    }

    static func makeBookmark(for url: URL) -> Data? {
        try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    // MARK: - Recent folders (Figma 4606:6206)

    static func loadRecent() -> [RecentFolderRecord] {
        if let data = UserDefaults.standard.data(forKey: recentKey),
           let decoded = try? JSONDecoder().decode([RecentFolderRecord].self, from: data),
           !decoded.isEmpty {
            return decoded
        }
        // Migrate single legacy bookmark into the recent list once.
        if let legacy = load(), let resolved = resolve(legacy) {
            let record = RecentFolderRecord(
                path: resolved.url.standardizedFileURL.path,
                bookmark: legacy,
                name: resolved.url.lastPathComponent,
                mediaCount: 0
            )
            saveRecent([record])
            return [record]
        }
        return []
    }

    static func saveRecent(_ records: [RecentFolderRecord]) {
        let trimmed = Array(records.prefix(maxRecent))
        if let data = try? JSONEncoder().encode(trimmed) {
            UserDefaults.standard.set(data, forKey: recentKey)
        }
        if let first = trimmed.first {
            save(first.bookmark)
        } else {
            clear()
        }
    }

    /// Inserts / bumps folder to the front of the recent list.
    @discardableResult
    static func remember(url: URL, mediaCount: Int) -> [RecentFolderRecord] {
        guard let bookmark = makeBookmark(for: url) else { return loadRecent() }
        let path = url.standardizedFileURL.path
        var list = loadRecent()
        let previousCount = list.first(where: { $0.path == path })?.mediaCount ?? 0
        list.removeAll { $0.path == path }
        list.insert(
            RecentFolderRecord(
                path: path,
                bookmark: bookmark,
                name: url.lastPathComponent,
                mediaCount: mediaCount > 0 ? mediaCount : previousCount
            ),
            at: 0
        )
        saveRecent(list)
        return list
    }

    static func updateMediaCount(path: String, count: Int) -> [RecentFolderRecord] {
        var list = loadRecent()
        guard let index = list.firstIndex(where: { $0.path == path }) else { return list }
        list[index].mediaCount = count
        saveRecent(list)
        return list
    }

    static func remove(path: String) -> [RecentFolderRecord] {
        var list = loadRecent()
        list.removeAll { $0.path == path }
        saveRecent(list)
        return list
    }
}
