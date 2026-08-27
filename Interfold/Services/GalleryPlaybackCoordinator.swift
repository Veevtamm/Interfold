import Foundation

/// Mute autoplay in the gallery: column-scaled budget + hover priority.
/// Not ObservableObject — cells own `allowedToPlay`; eviction uses callbacks
/// so only affected cells update.
@MainActor
final class GalleryPlaybackCoordinator {
    static let shared = GalleryPlaybackCoordinator()

    /// Concurrent slots: 16 @ 4 cols → 8 @ 12 cols.
    static func budget(for columns: Int) -> Int {
        let cols = min(
            max(columns, DesignTokens.columnCountMin),
            DesignTokens.columnCountMax
        )
        return max(8, 20 - cols)
    }

    private struct Entry {
        let id: String
        var isHovered: Bool
        var onGranted: () -> Void
        var onRevoked: () -> Void
    }

    private var columns = DesignTokens.columnCountMin
    private var playing: [Entry] = []
    /// Visible but over budget — promoted when a slot frees.
    private var waiting: [Entry] = []

    var budget: Int { Self.budget(for: columns) }

    func setColumns(_ columns: Int) {
        let clamped = min(
            max(columns, DesignTokens.columnCountMin),
            DesignTokens.columnCountMax
        )
        guard self.columns != clamped else { return }
        self.columns = clamped
        enforceBudget()
        promoteWaiters()
    }

    /// Request play. Hover can steal a non-hover slot. Returns whether this id may play now.
    @discardableResult
    func requestPlay(
        id: String,
        isHovered: Bool,
        onGranted: @escaping () -> Void,
        onRevoked: @escaping () -> Void
    ) -> Bool {
        removeWaiting(id: id)

        if let index = playing.firstIndex(where: { $0.id == id }) {
            var entry = playing.remove(at: index)
            entry.isHovered = isHovered
            entry.onGranted = onGranted
            entry.onRevoked = onRevoked
            playing.append(entry)
            return true
        }

        let entry = Entry(
            id: id,
            isHovered: isHovered,
            onGranted: onGranted,
            onRevoked: onRevoked
        )

        if playing.count < budget {
            playing.append(entry)
            return true
        }

        if isHovered, let victim = playing.firstIndex(where: { !$0.isHovered }) {
            revokePlaying(at: victim)
            playing.append(entry)
            return true
        }

        waiting.removeAll { $0.id == id }
        waiting.append(entry)
        return false
    }

    func release(id: String) {
        let wasPlaying = playing.contains { $0.id == id }
        playing.removeAll { $0.id == id }
        removeWaiting(id: id)
        if wasPlaying {
            promoteWaiters()
        }
    }

    func releaseAll() {
        let active = playing
        playing.removeAll()
        waiting.removeAll()
        for entry in active {
            entry.onRevoked()
        }
    }

    func isActive(_ id: String) -> Bool {
        playing.contains { $0.id == id }
    }

    // MARK: - Private

    private func enforceBudget() {
        while playing.count > budget {
            if let index = playing.firstIndex(where: { !$0.isHovered }) {
                revokePlaying(at: index)
            } else {
                revokePlaying(at: 0)
            }
        }
    }

    private func promoteWaiters() {
        while playing.count < budget, !waiting.isEmpty {
            // Hover waiters first, then oldest ambient.
            let index = waiting.firstIndex(where: \.isHovered) ?? 0
            let entry = waiting.remove(at: index)
            playing.append(entry)
            entry.onGranted()
        }
    }

    private func revokePlaying(at index: Int) {
        let entry = playing.remove(at: index)
        entry.onRevoked()
        // Keep as waiter so a freed slot can restore ambient play.
        waiting.removeAll { $0.id == entry.id }
        waiting.append(entry)
    }

    private func removeWaiting(id: String) {
        waiting.removeAll { $0.id == id }
    }
}
