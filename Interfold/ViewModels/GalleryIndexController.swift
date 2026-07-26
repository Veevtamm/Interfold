import Foundation
import SwiftUI

/// Folder scan + FSEvents watcher + media index (Gallery grid source of truth).
@MainActor
final class GalleryIndexController: ObservableObject {
    /// Gallery grid source — `didSet` keeps `AppSession.visibleItems` in sync (Combine `$mediaIndex` alone can miss updates across nested `ObservableObject`s).
    @Published var mediaIndex: MediaIndex = .empty {
        didSet { onMediaIndexChange?() }
    }
    @Published var scanProgress = ScanProgress()

    /// Fired whenever `mediaIndex` is assigned (including identical fingerprints after a re-set).
    var onMediaIndexChange: (() -> Void)?
    /// Bookmark / recent-folder update after a successful scan commit.
    var onRememberFolder: ((URL, Int) -> Void)?
    /// Open viewer item id, if any — used by `finishScan` to detect external deletes.
    var openViewerItemID: (() -> String?)?
    /// Called when finishScan finds the open viewer item gone.
    var onViewerItemMissing: (() -> Void)?

    private let scanner = FolderScanner()
    private var scanGeneration = 0
    /// When true, keep `mediaIndex` until the scan finishes, then swap once.
    private var preservesGalleryDuringScan = false
    /// FSEvents on the open root — external Finder add/remove → quiet rescan.
    private var folderWatcher: FolderChangeWatcher?
    /// Coalesce watcher pings that arrive while a scan is already running.
    private var pendingExternalRescan = false
    /// True between `startScan` and matching `finishScan` (includes quiet scans).
    private var isScanInFlight = false

    /// - Parameter quiet: No Scanning chip; keep grid until fingerprint swap (external FSEvents / reopen verify).
    func startScan(
        root: URL,
        quiet: Bool = false,
        sortMode: GallerySortMode,
        sortOrder: GallerySortOrder,
        columns: Int
    ) {
        scanGeneration += 1
        let generation = scanGeneration
        isScanInFlight = true
        // Post-import / external: keep the current grid until commit.
        // Folder switch / first open: empty → centered “Looking for media…”.
        preservesGalleryDuringScan = !mediaIndex.isEmpty
        if !preservesGalleryDuringScan {
            DesignTokens.withoutAnimation {
                mediaIndex = .empty
            }
        }

        let scanner = scanner
        var quietVerify = quiet && preservesGalleryDuringScan
        let allowPartialPaint = !preservesGalleryDuringScan

        if quietVerify {
            // Keep finished UI so the Scanning chip never flashes.
            scanProgress = ScanProgress(
                scannedFiles: mediaIndex.count,
                mediaFound: mediaIndex.count,
                isFinished: true
            )
        } else {
            scanProgress = ScanProgress()
        }

        // Instant paint from disk snapshot when we have nothing on screen yet.
        if !preservesGalleryDuringScan,
           let cached = MediaIndexStore.load(root: root),
           !cached.isEmpty {
            var index = MediaIndex(items: cached)
            index.sort(by: sortMode, order: sortOrder, root: root)
            DesignTokens.withoutAnimation {
                mediaIndex = index
            }
            // Finished UI — background verify stays quiet (no Scanning chip).
            scanProgress = ScanProgress(
                scannedFiles: index.count,
                mediaFound: index.count,
                isFinished: true
            )
            quietVerify = true
            prefetchThumbnails(for: index.items, columns: columns)
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            await scanner.cancel()

            let onPartial: (@Sendable ([MediaItem]) -> Void)?
            if allowPartialPaint && !quietVerify {
                onPartial = { partial in
                    Task { @MainActor [weak self] in
                        self?.publishPartialScan(
                            partial,
                            generation: generation,
                            root: root,
                            sortMode: sortMode,
                            sortOrder: sortOrder,
                            columns: columns
                        )
                    }
                }
            } else {
                onPartial = nil
            }

            let items = await scanner.scan(
                root: root,
                onProgress: { progress in
                    Task { @MainActor [weak self] in
                        self?.applyScanProgressUI(
                            progress,
                            generation: generation,
                            quiet: quietVerify
                        )
                    }
                },
                onPartial: onPartial
            )

            var index = MediaIndex(items: items)
            if !items.isEmpty {
                index.sort(by: sortMode, order: sortOrder, root: root)
            }
            MediaIndexStore.save(root: root, items: index.items)

            await MainActor.run { [weak self] in
                self?.finishScan(
                    index,
                    generation: generation,
                    root: root,
                    sortMode: sortMode,
                    sortOrder: sortOrder,
                    columns: columns
                )
            }
        }
    }

    /// Bump generation, clear flags, stop watcher, cancel scanner, empty index (for clearFolderSession).
    func cancelScanAndReset() {
        scanGeneration += 1
        preservesGalleryDuringScan = false
        pendingExternalRescan = false
        isScanInFlight = false
        stopWatcher()
        Task { await scanner.cancel() }
        mediaIndex = .empty
        scanProgress = ScanProgress()
    }

    func stopWatcher() {
        folderWatcher?.stop()
        folderWatcher = nil
    }

    func startWatcher(root: URL, onChange: @escaping () -> Void) {
        stopWatcher()
        pendingExternalRescan = false
        let watcher = FolderChangeWatcher {
            Task { @MainActor in
                onChange()
            }
        }
        folderWatcher = watcher
        _ = watcher.start(url: root)
    }

    func flushWatcher() {
        folderWatcher?.flush()
    }

    /// Quiet external rescan (FSEvents). Keeps the grid; no Scanning chip.
    func refreshQuietly(
        root: URL,
        sortMode: GallerySortMode,
        sortOrder: GallerySortOrder,
        columns: Int
    ) {
        startScan(
            root: root,
            quiet: true,
            sortMode: sortMode,
            sortOrder: sortOrder,
            columns: columns
        )
    }

    func applySort(root: URL, sortMode: GallerySortMode, sortOrder: GallerySortOrder) {
        guard !mediaIndex.isEmpty else { return }
        var index = mediaIndex
        index.sort(by: sortMode, order: sortOrder, root: root)
        DesignTokens.withoutAnimation {
            mediaIndex = index
        }
    }

    /// FSEvents / app activation: files changed outside the app while this folder is open.
    func handleExternalChange(
        root: URL?,
        sortMode: GallerySortMode,
        sortOrder: GallerySortOrder,
        columns: Int
    ) {
        guard let root else { return }
        if isScanInFlight {
            pendingExternalRescan = true
            return
        }
        refreshQuietly(
            root: root,
            sortMode: sortMode,
            sortOrder: sortOrder,
            columns: columns
        )
    }

    private func applyScanProgressUI(
        _ progress: ScanProgress,
        generation: Int,
        quiet: Bool
    ) {
        guard scanGeneration == generation else { return }
        if quiet { return }
        var live = progress
        if live.isFinished {
            live.isFinished = false
        }
        scanProgress = live
    }

    /// First sorted chunk while the walk continues (cold open, no disk snapshot).
    private func publishPartialScan(
        _ items: [MediaItem],
        generation: Int,
        root: URL,
        sortMode: GallerySortMode,
        sortOrder: GallerySortOrder,
        columns: Int
    ) {
        guard scanGeneration == generation else { return }
        // Only the first paint — avoid reshuffling the grid on every batch.
        guard mediaIndex.isEmpty else { return }

        var index = MediaIndex(items: items)
        index.sort(by: sortMode, order: sortOrder, root: root)
        DesignTokens.withoutAnimation {
            mediaIndex = index
        }
        scanProgress = ScanProgress(
            scannedFiles: items.count,
            mediaFound: items.count,
            isFinished: false
        )
        prefetchThumbnails(for: index.items, columns: columns)
    }

    private func finishScan(
        _ index: MediaIndex,
        generation: Int,
        root: URL,
        sortMode: GallerySortMode,
        sortOrder: GallerySortOrder,
        columns: Int
    ) {
        guard scanGeneration == generation else { return }
        preservesGalleryDuringScan = false
        isScanInFlight = false

        let unchanged = MediaIndexStore.fingerprintsMatch(mediaIndex.items, index.items)
        if !unchanged {
            DesignTokens.withoutAnimation {
                mediaIndex = index
            }
        }

        // Viewer was on a file that disappeared externally.
        if let viewerID = openViewerItemID?(),
           !index.items.contains(where: { $0.id == viewerID }) {
            onViewerItemMissing?()
        }

        scanProgress = ScanProgress(
            scannedFiles: index.count,
            mediaFound: index.count,
            isFinished: true
        )
        onRememberFolder?(root, index.count)
        prefetchThumbnails(for: index.items, columns: columns)

        if pendingExternalRescan {
            pendingExternalRescan = false
            startScan(
                root: root,
                quiet: true,
                sortMode: sortMode,
                sortOrder: sortOrder,
                columns: columns
            )
        }
    }

    /// ~2–3 screens of cells at the current column count.
    private func prefetchThumbnails(for items: [MediaItem], columns: Int) {
        let cols = max(columns, DesignTokens.columnCountMin)
        let count = min(items.count, cols * 8)
        guard count > 0 else { return }
        let prefix = Array(items.prefix(count))
        Task.detached(priority: .utility) {
            await ThumbnailCache.shared.prefetch(prefix)
        }
    }
}
