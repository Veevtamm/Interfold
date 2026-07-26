import CryptoKit
import Foundation

/// Disk-backed snapshot of a folder's media list for instant reopen / quiet verify.
enum MediaIndexStore {
    private struct Payload: Codable, Sendable {
        var rootPath: String
        var savedAt: TimeInterval
        var entries: [Entry]
    }

    private struct Entry: Codable, Sendable {
        var relativePath: String
        var kind: String
        var byteSize: Int64
        var modifiedAt: TimeInterval
    }

    private static let folderName = "Interfold/Indexes"

    /// Loads a previously saved index for `root`, or `nil` if missing / unreadable.
    static func load(root: URL) -> [MediaItem]? {
        let fileURL = fileURL(for: root)
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            return nil
        }
        let rootPath = root.standardizedFileURL.path
        guard payload.rootPath == rootPath else { return nil }

        var items: [MediaItem] = []
        items.reserveCapacity(payload.entries.count)
        for entry in payload.entries {
            guard let kind = MediaKind(rawValue: entry.kind) else { continue }
            let url = root.appendingPathComponent(entry.relativePath)
            items.append(
                MediaItem(
                    url: url,
                    kind: kind,
                    byteSize: entry.byteSize,
                    modifiedAt: Date(timeIntervalSince1970: entry.modifiedAt)
                )
            )
        }
        return items
    }

    static func save(root: URL, items: [MediaItem]) {
        let rootURL = root.standardizedFileURL
        let rootPath = rootURL.path
        let entries: [Entry] = items.compactMap { item in
            let relative = item.pathRelative(to: rootURL)
            guard !relative.isEmpty else { return nil }
            return Entry(
                relativePath: relative,
                kind: item.kind.rawValue,
                byteSize: item.byteSize,
                modifiedAt: item.modifiedAt.timeIntervalSince1970
            )
        }
        let payload = Payload(
            rootPath: rootPath,
            savedAt: Date().timeIntervalSince1970,
            entries: entries
        )
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let fileURL = fileURL(for: rootURL)
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }

    static func remove(root: URL) {
        try? FileManager.default.removeItem(at: fileURL(for: root))
    }

    /// True when both lists describe the same files (path + mtime + size + kind).
    static func fingerprintsMatch(_ a: [MediaItem], _ b: [MediaItem]) -> Bool {
        guard a.count == b.count else { return false }
        let left = Set(a.map(fingerprint))
        let right = Set(b.map(fingerprint))
        return left == right
    }

    private static func fingerprint(_ item: MediaItem) -> String {
        "\(item.id)|\(item.kind.rawValue)|\(item.byteSize)|\(item.modifiedAt.timeIntervalSince1970)"
    }

    private static func fileURL(for root: URL) -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let digest = SHA256.hash(data: Data(root.standardizedFileURL.path.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return support
            .appendingPathComponent(folderName, isDirectory: true)
            .appendingPathComponent("\(digest).json")
    }
}
