import Foundation

struct ScanProgress: Sendable, Equatable {
    var scannedFiles: Int = 0
    var mediaFound: Int = 0
    var isFinished: Bool = false
}

actor FolderScanner {
    private var currentTask: Task<[MediaItem], Never>?

    func cancel() async {
        currentTask?.cancel()
        _ = await currentTask?.value
        currentTask = nil
    }

    /// Enumerates media off the main thread. Progress / partial callbacks are non-blocking.
    func scan(
        root: URL,
        onProgress: @Sendable @escaping (ScanProgress) -> Void,
        onPartial: (@Sendable ([MediaItem]) -> Void)? = nil
    ) async -> [MediaItem] {
        await cancel()
        let task = Task<[MediaItem], Never> {
            await Self.enumerate(root: root, onProgress: onProgress, onPartial: onPartial)
        }
        currentTask = task
        let items = await task.value
        if currentTask == task {
            currentTask = nil
        }
        return items
    }

    private static func enumerate(
        root: URL,
        onProgress: @escaping @Sendable (ScanProgress) -> Void,
        onPartial: (@Sendable ([MediaItem]) -> Void)?
    ) async -> [MediaItem] {
        let gate = CancellationGate()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let queue = DispatchQueue(label: "app.interfold.folder-scanner", qos: .userInitiated)
                queue.async {
                    let items = Self.enumerateSync(
                        root: root,
                        gate: gate,
                        onProgress: onProgress,
                        onPartial: onPartial
                    )
                    continuation.resume(returning: items)
                }
            }
        } onCancel: {
            gate.cancel()
        }
    }

    private static func enumerateSync(
        root: URL,
        gate: CancellationGate,
        onProgress: @escaping @Sendable (ScanProgress) -> Void,
        onPartial: (@Sendable ([MediaItem]) -> Void)?
    ) -> [MediaItem] {
        var progress = ScanProgress()
        var items: [MediaItem] = []
        items.reserveCapacity(256)
        var filesSinceProgress = 0
        var didEmitPartial = false
        /// First screen-ish chunk so “Looking for media…” can clear before the full walk ends.
        let partialThreshold = 64

        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .isHiddenKey,
        ]

        defer {
            progress.isFinished = true
            onProgress(progress)
        }

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return items
        }

        for case let fileURL as URL in enumerator {
            if gate.isCancelled { break }

            progress.scannedFiles += 1
            filesSinceProgress += 1

            // Extension check first — skip resourceValues for non-media.
            guard let kind = MediaExtensions.kind(for: fileURL) else {
                if filesSinceProgress >= 400 {
                    filesSinceProgress = 0
                    onProgress(progress)
                }
                continue
            }

            do {
                let values = try fileURL.resourceValues(forKeys: Set(keys))
                if values.isDirectory == true { continue }
                if values.isRegularFile != true { continue }
                if values.isHidden == true { continue }

                let size = Int64(values.fileSize ?? 0)
                let modified = values.contentModificationDate ?? .distantPast
                items.append(
                    MediaItem(url: fileURL, kind: kind, byteSize: size, modifiedAt: modified)
                )
                progress.mediaFound += 1

                if !didEmitPartial, items.count >= partialThreshold {
                    didEmitPartial = true
                    onPartial?(items)
                }

                if progress.mediaFound.isMultiple(of: 64) {
                    filesSinceProgress = 0
                    onProgress(progress)
                }
            } catch {
                continue
            }
        }

        return items
    }
}

/// Shared cancel flag for the sync enumerator thread.
private final class CancellationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
