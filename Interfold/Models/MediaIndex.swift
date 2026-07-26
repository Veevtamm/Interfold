import Foundation

struct MediaIndex: Sendable {
    private(set) var items: [MediaItem]
    private var indexByID: [String: Int]

    static let empty = MediaIndex(items: [])

    init(items: [MediaItem]) {
        self.items = items
        var map: [String: Int] = [:]
        map.reserveCapacity(items.count)
        for (i, item) in items.enumerated() {
            map[item.id] = i
        }
        self.indexByID = map
    }

    var count: Int { items.count }
    var isEmpty: Bool { items.isEmpty }

    subscript(index: Int) -> MediaItem? {
        guard items.indices.contains(index) else { return nil }
        return items[index]
    }

    func index(of id: String) -> Int? {
        indexByID[id]
    }

    func item(id: String) -> MediaItem? {
        guard let i = indexByID[id] else { return nil }
        return items[i]
    }

    mutating func append(_ batch: [MediaItem]) {
        guard !batch.isEmpty else { return }
        // Duplicate `id`s break LazyVGrid/ForEach identity (shared cell @State → wrong thumbnails).
        let unique = batch.filter { indexByID[$0.id] == nil }
        guard !unique.isEmpty else { return }
        let start = items.count
        items.reserveCapacity(start + unique.count)
        items.append(contentsOf: unique)
        for (offset, item) in unique.enumerated() {
            indexByID[item.id] = start + offset
        }
    }

    mutating func sort(by mode: GallerySortMode, order: GallerySortOrder, root: URL) {
        switch mode {
        case .random:
            items.shuffle()
            if order == .descending {
                items.reverse()
            }
        case .folder, .name, .date, .type:
            items.sort { mode.areInOrder($0, $1, root: root, order: order) }
        }
        rebuildIndexMap()
    }

    /// Flip current sequence (Order toggle while Random — keeps the shuffle).
    mutating func reverseOrder() {
        items.reverse()
        rebuildIndexMap()
    }

    func neighbor(of id: String, delta: Int) -> MediaItem? {
        guard let i = indexByID[id] else { return nil }
        return self[i + delta]
    }

    /// Filename filter (`localizedStandardContains`). Empty / whitespace → all items.
    func items(matchingFilename query: String) -> [MediaItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { $0.fileName.localizedStandardContains(trimmed) }
    }

    /// Neighbor within a filtered list (search-aware ←/→).
    func neighbor(of id: String, delta: Int, in filtered: [MediaItem]) -> MediaItem? {
        guard let index = filtered.firstIndex(where: { $0.id == id }) else { return nil }
        let next = index + delta
        guard filtered.indices.contains(next) else { return nil }
        return filtered[next]
    }

    private mutating func rebuildIndexMap() {
        indexByID.removeAll(keepingCapacity: true)
        for (i, item) in items.enumerated() {
            indexByID[item.id] = i
        }
    }
}
