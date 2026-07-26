import CoreServices
import Foundation
import os.log

/// Recursive FSEvents watch on an open gallery root. Coalesces bursts (copy / unzip).
final class FolderChangeWatcher: @unchecked Sendable {
    private static let log = Logger(
        subsystem: "com.veevtamm.Interfold",
        category: "FolderChangeWatcher"
    )

    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "app.interfold.folder-watcher")
    private var debounceWork: DispatchWorkItem?
    private let debounceNanoseconds: UInt64
    private let onChange: @Sendable () -> Void

    /// - Parameters:
    ///   - debounceSeconds: Extra coalesce after FSEvents latency (Finder multi-file drops).
    ///   - onChange: Called on the watcher queue; hop to MainActor in the client.
    init(
        debounceSeconds: TimeInterval = 0.45,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.debounceNanoseconds = UInt64(max(debounceSeconds, 0.05) * 1_000_000_000)
        self.onChange = onChange
    }

    @discardableResult
    func start(url: URL) -> Bool {
        stop()

        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
            Self.log.error("Watch path missing: \(path, privacy: .public)")
            return false
        }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let paths = [path] as CFArray
        // File-level events are more reliable for deep trees than directory-only.
        // Own-process writes are coalesced in AppSession while a scan is running.
        let flags = UInt32(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagWatchRoot
        )
        let latency: CFTimeInterval = 0.5

        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            { _, info, numEvents, _, eventFlags, _ in
                guard let info, numEvents > 0 else { return }
                let watcher = Unmanaged<FolderChangeWatcher>
                    .fromOpaque(info)
                    .takeUnretainedValue()
                watcher.handleRawEvents(
                    numEvents: Int(numEvents),
                    eventFlags: eventFlags
                )
            },
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        ) else {
            Self.log.error("FSEventStreamCreate failed for \(path, privacy: .public)")
            return false
        }

        stream = created
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            Self.log.error("FSEventStreamStart failed for \(path, privacy: .public)")
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            stream = nil
            return false
        }

        Self.log.info("Watching \(path, privacy: .public)")
        return true
    }

    /// Push any coalesced kernel events through (e.g. after returning from Finder).
    func flush() {
        guard let stream else { return }
        FSEventStreamFlushAsync(stream)
    }

    func stop() {
        debounceWork?.cancel()
        debounceWork = nil
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit {
        stop()
    }

    private func handleRawEvents(
        numEvents: Int,
        eventFlags: UnsafePointer<FSEventStreamEventFlags>
    ) {
        for index in 0..<numEvents {
            if Self.isRelevant(flags: eventFlags[index]) {
                scheduleNotify()
                return
            }
        }
    }

    private static func isRelevant(flags: FSEventStreamEventFlags) -> Bool {
        // Control-only packets from the stream — not content changes.
        if flags == UInt32(kFSEventStreamEventFlagHistoryDone) { return false }

        let interesting = UInt32(
            kFSEventStreamEventFlagItemCreated
                | kFSEventStreamEventFlagItemRemoved
                | kFSEventStreamEventFlagItemRenamed
                | kFSEventStreamEventFlagItemModified
                | kFSEventStreamEventFlagItemInodeMetaMod
                | kFSEventStreamEventFlagItemCloned
                | kFSEventStreamEventFlagRootChanged
                | kFSEventStreamEventFlagMustScanSubDirs
        )
        if flags & interesting != 0 { return true }

        // Directory-level (non-FileEvents) change, or unclassified item touch.
        let controlOnly = UInt32(
            kFSEventStreamEventFlagHistoryDone
                | kFSEventStreamEventFlagKernelDropped
                | kFSEventStreamEventFlagUserDropped
                | kFSEventStreamEventFlagEventIdsWrapped
        )
        return flags & ~controlOnly != 0
    }

    private func scheduleNotify() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Self.log.debug("External folder change coalesced")
            self?.onChange()
        }
        debounceWork = work
        queue.asyncAfter(
            deadline: .now() + .nanoseconds(Int(debounceNanoseconds)),
            execute: work
        )
    }
}
