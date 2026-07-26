import Foundation

/// Asc / Desc for gallery sort modes. Default: descending.
enum GallerySortOrder: String, CaseIterable, Sendable, Equatable {
    case ascending
    case descending

    var settingsLabel: String {
        switch self {
        case .ascending: return "Asc"
        case .descending: return "Desc"
        }
    }

    var toggled: GallerySortOrder {
        switch self {
        case .ascending: return .descending
        case .descending: return .ascending
        }
    }
}

/// Gallery sort criterion. Direction is `GallerySortOrder` (Asc / Desc).
enum GallerySortMode: String, CaseIterable, Sendable, Equatable {
    /// Relative path from session root → files from the same folder stay together.
    case folder
    /// File name A→Z (`localizedStandardCompare`).
    case name
    /// Modification date, newest first when Asc.
    case date
    /// `image` → `gif` → `video`, then name.
    case type
    /// Fisher–Yates shuffle each time the mode is applied (or re-selected).
    case random

    func areInOrder(_ a: MediaItem, _ b: MediaItem, root: URL, order: GallerySortOrder) -> Bool {
        let primary = compare(a, b, root: root)
        if primary != .orderedSame {
            switch order {
            case .ascending: return primary == .orderedAscending
            case .descending: return primary == .orderedDescending
            }
        }
        let tie = a.id.localizedStandardCompare(b.id)
        switch order {
        case .ascending: return tie == .orderedAscending
        case .descending: return tie == .orderedDescending
        }
    }

    private func compare(_ a: MediaItem, _ b: MediaItem, root: URL) -> ComparisonResult {
        switch self {
        case .folder:
            return a.pathRelative(to: root)
                .localizedStandardCompare(b.pathRelative(to: root))
        case .name:
            return a.fileName.localizedStandardCompare(b.fileName)
        case .date:
            if a.modifiedAt == b.modifiedAt { return .orderedSame }
            return a.modifiedAt > b.modifiedAt ? .orderedAscending : .orderedDescending
        case .type:
            let rankA = a.kind.sortRank
            let rankB = b.kind.sortRank
            if rankA != rankB {
                return rankA < rankB ? .orderedAscending : .orderedDescending
            }
            return a.fileName.localizedStandardCompare(b.fileName)
        case .random:
            // Deterministic fallback only; `MediaIndex.sort` shuffles instead.
            return a.id.localizedStandardCompare(b.id)
        }
    }
}

extension MediaKind {
    /// Stable order for `.type` sort: image → gif → video.
    fileprivate var sortRank: Int {
        switch self {
        case .image: return 0
        case .gif: return 1
        case .video: return 2
        }
    }
}

extension MediaItem {
    func pathRelative(to root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath) else { return path }
        var relative = String(path.dropFirst(rootPath.count))
        if relative.hasPrefix("/") {
            relative.removeFirst()
        }
        return relative
    }
}
