import Combine
import Foundation
import SwiftUI

/// UI-facing import flow (link + clipboard). No chrome — bind your sheet/panel to these properties.
///
/// Contract for UI:
/// 1. Open Add → `source == .menu` (link + clipboard chips)
/// 2. Link: paste → `parse()` → select → `download()`
/// 3. Clipboard: `loadClipboard()` → `saveClipboard()`
/// 4. On `.finished`, refresh gallery (AppSession does this when wired)
@MainActor
final class ImportSession: ObservableObject {
    enum Phase: Equatable {
        case idle
        case parsing
        case ready
        case downloading
        case finished
        case failed
    }

    /// Figma Add: chooser → link (`4666:498`) or clipboard (`4665:219`).
    enum Source: Equatable {
        case menu
        case link
        case clipboard
    }

    @Published var phase: Phase = .idle
    @Published var source: Source = .menu
    @Published var linkText: String = ""
    @Published var platform: SocialPlatform?
    @Published var assets: [RemoteMediaAsset] = []
    @Published var clipboardItems: [ClipboardMediaItem] = []
    @Published var selectedIDs: Set<String> = []
    @Published var errorMessage: String?
    /// Figma `4666:642`: unsupported link chip instead of content panel.
    @Published private(set) var isUnsupportedLink = false
    @Published var savedFiles: [RemoteMediaDownloader.SavedFile] = []
    @Published var savedClipboardURLs: [URL] = []
    /// 0…1 while `phase == .downloading`
    @Published var downloadProgress: Double = 0
    @Published var downloadedCount: Int = 0
    @Published var downloadTotal: Int = 0
    /// Asset IDs whose preview is collapsed (eye). Empty = all previews visible.
    @Published var hiddenPreviewIDs: Set<String> = []

    /// Open gallery folder or a user-picked save folder. Required before `download()` / `saveClipboard()`.
    @Published var destinationFolderURL: URL?

    private var unsupportedDismissTask: Task<Void, Never>?

    var canParse: Bool {
        source == .link
            && phase != .parsing && phase != .downloading
            && !linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canDownload: Bool {
        guard phase == .ready, destinationFolderURL != nil, !selectedIDs.isEmpty else { return false }
        switch source {
        case .link, .clipboard:
            return true
        case .menu:
            return false
        }
    }

    /// Figma `4606:24367`: collapse to black Download/Save chip while downloading / just finished.
    var showsDownloadChrome: Bool {
        switch phase {
        case .downloading, .finished:
            return true
        case .idle, .parsing, .ready, .failed:
            return false
        }
    }

    var selectedAssets: [RemoteMediaAsset] {
        assets.filter { selectedIDs.contains($0.id) }
    }

    private var phaseAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.importPanelFadeDuration,
            reduceMotion: DesignTokens.prefersReducedMotion
        )
    }

    func selectLinkSource() {
        cancelUnsupportedDismiss()
        let destination = destinationFolderURL
        linkText = ""
        platform = nil
        assets = []
        clipboardItems = []
        selectedIDs = []
        hiddenPreviewIDs = []
        errorMessage = nil
        isUnsupportedLink = false
        savedFiles = []
        savedClipboardURLs = []
        downloadProgress = 0
        downloadedCount = 0
        downloadTotal = 0
        // Stay on `.link` — never bounce through `.menu` (avoids menu flash).
        phase = .idle
        source = .link
        destinationFolderURL = destination
    }

    /// Detect platform without parsing media (for UI badges).
    func detectedPlatform(for link: String = "") -> SocialPlatform? {
        let raw = (link.isEmpty ? linkText : link).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), url.scheme != nil else { return nil }
        return SocialPostParser.platform(for: url)
    }

    func parse() async {
        let trimmed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            fail(SocialPostParserError.unsupportedURL)
            return
        }

        source = .link
        errorMessage = nil
        isUnsupportedLink = false
        assets = []
        clipboardItems = []
        selectedIDs = []
        hiddenPreviewIDs = []
        savedFiles = []
        savedClipboardURLs = []
        downloadProgress = 0
        downloadedCount = 0
        downloadTotal = 0

        let detected = detectedPlatform(for: trimmed)
        platform = detected
        // Figma `4666:642`: unsupported → chip immediately (no Looking up).
        guard detected != nil else {
            withAnimation(phaseAnimation) {
                fail(SocialPostParserError.unsupportedURL)
            }
            return
        }

        phase = .parsing

        do {
            let parsed = try await SocialPostParser.parse(trimmed)
            withAnimation(phaseAnimation) {
                assets = parsed
                selectedIDs = Set(parsed.map(\.id))
                hiddenPreviewIDs = []
                platform = platform ?? detectedPlatform(for: trimmed)
                if parsed.isEmpty {
                    fail(SocialPostParserError.emptyMedia)
                } else {
                    phase = .ready
                }
            }
        } catch {
            withAnimation(phaseAnimation) {
                fail(error)
            }
        }
    }

    func toggleSelection(id: String) {
        guard source == .link || source == .clipboard else { return }
        guard phase == .ready || phase == .finished else { return }
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
        if phase == .finished {
            reopenForEditing()
        }
    }

    func selectAll() {
        guard phase == .ready || phase == .finished else { return }
        switch source {
        case .link:
            selectedIDs = Set(assets.map(\.id))
        case .clipboard:
            selectedIDs = Set(clipboardItems.map(\.id))
        case .menu:
            return
        }
        if phase == .finished {
            reopenForEditing()
        }
    }

    func deselectAll() {
        guard source == .link || source == .clipboard else { return }
        guard phase == .ready || phase == .finished else { return }
        selectedIDs = []
    }

    func togglePreviewHidden(id: String) {
        let known: Bool = {
            switch source {
            case .link:
                return assets.contains(where: { $0.id == id })
            case .clipboard:
                return clipboardItems.contains(where: { $0.id == id })
            case .menu:
                return false
            }
        }()
        guard known else { return }
        if hiddenPreviewIDs.contains(id) {
            hiddenPreviewIDs.remove(id)
        } else {
            hiddenPreviewIDs.insert(id)
        }
    }

    func isPreviewVisible(id: String) -> Bool {
        !hiddenPreviewIDs.contains(id)
    }

    /// Rename before save. Keeps asset `id` stable.
    func renameAsset(id: String, fileName: String) {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        switch source {
        case .link:
            guard let index = assets.firstIndex(where: { $0.id == id }) else { return }
            let old = assets[index]
            guard old.suggestedFileName != trimmed else { return }
            assets[index] = RemoteMediaAsset(
                downloadURL: old.downloadURL,
                kind: old.kind,
                suggestedFileName: trimmed,
                sourcePostURL: old.sourcePostURL,
                index: old.index,
                referer: old.referer
            )
        case .clipboard:
            guard let index = clipboardItems.firstIndex(where: { $0.id == id }) else { return }
            let old = clipboardItems[index]
            guard old.suggestedFileName != trimmed else { return }
            clipboardItems[index] = old.withFileName(trimmed)
        case .menu:
            return
        }

        if phase == .finished {
            reopenForEditing()
        }
    }

    /// Short label for Save Folder chip (`parent/name`).
    func destinationLabel(galleryRoot: URL?) -> String {
        guard let destinationFolderURL else { return "—" }
        if let root = galleryRoot {
            let rootPath = root.standardizedFileURL.path
            let destPath = destinationFolderURL.standardizedFileURL.path
            if destPath == rootPath {
                return root.lastPathComponent
            }
            if destPath.hasPrefix(rootPath + "/") {
                let relative = String(destPath.dropFirst(rootPath.count + 1))
                return "\(root.lastPathComponent)/\(relative)"
            }
        }
        let parent = destinationFolderURL.deletingLastPathComponent().lastPathComponent
        let name = destinationFolderURL.lastPathComponent
        if parent.isEmpty || parent == "/" {
            return name
        }
        return "\(parent)/\(name)"
    }

    /// Downloads only `selectedIDs` into `destinationFolderURL`.
    @discardableResult
    func download(options: RemoteMediaDownloader.Options = .init()) async -> [RemoteMediaDownloader.SavedFile] {
        guard source == .link else { return [] }
        guard let directory = destinationFolderURL else {
            fail(RemoteMediaDownloaderError.directoryNotFound)
            return []
        }
        let selected = selectedAssets
        guard !selected.isEmpty else {
            fail(RemoteMediaDownloaderError.emptySelection)
            return []
        }

        phase = .downloading
        errorMessage = nil
        savedFiles = []
        savedClipboardURLs = []
        downloadTotal = selected.count
        downloadedCount = 0
        downloadProgress = 0

        do {
            let saved = try await RemoteMediaDownloader.download(
                selected,
                to: directory,
                options: options,
                onProgress: { [weak self] done, total in
                    Task { @MainActor in
                        self?.downloadedCount = done
                        self?.downloadTotal = total
                        self?.downloadProgress = total == 0 ? 0 : Double(done) / Double(total)
                    }
                }
            )
            savedFiles = saved
            downloadProgress = 1
            downloadedCount = saved.count
            phase = .finished
            return saved
        } catch {
            fail(error)
            return []
        }
    }

    /// Saves selected clipboard items into `destinationFolderURL`.
    @discardableResult
    func saveClipboard() async -> [URL] {
        guard source == .clipboard else { return [] }
        guard let directory = destinationFolderURL else {
            fail(RemoteMediaDownloaderError.directoryNotFound)
            return []
        }
        let items = clipboardItems.filter { selectedIDs.contains($0.id) }
        guard !items.isEmpty else {
            fail(RemoteMediaDownloaderError.emptySelection)
            return []
        }

        phase = .downloading
        errorMessage = nil
        savedFiles = []
        savedClipboardURLs = []
        downloadTotal = items.count
        downloadedCount = 0
        downloadProgress = 0

        do {
            let saved = try ClipboardMediaReader.save(
                items,
                to: directory,
                onProgress: { [weak self] done, total in
                    Task { @MainActor in
                        self?.downloadedCount = done
                        self?.downloadTotal = total
                        self?.downloadProgress = total == 0 ? 0 : Double(done) / Double(total)
                    }
                }
            )
            savedClipboardURLs = saved
            downloadProgress = 1
            downloadedCount = saved.count
            phase = .finished
            return saved
        } catch {
            fail(error)
            return []
        }
    }

    func reset() {
        cancelUnsupportedDismiss()
        phase = .idle
        source = .menu
        linkText = ""
        platform = nil
        assets = []
        clipboardItems = []
        selectedIDs = []
        hiddenPreviewIDs = []
        errorMessage = nil
        isUnsupportedLink = false
        savedFiles = []
        savedClipboardURLs = []
        downloadProgress = 0
        downloadedCount = 0
        downloadTotal = 0
    }

    /// After unsupported chip: back to empty paste field (same link session).
    func returnToEmptyLinkField() {
        cancelUnsupportedDismiss()
        let destination = destinationFolderURL
        linkText = ""
        platform = nil
        assets = []
        clipboardItems = []
        selectedIDs = []
        hiddenPreviewIDs = []
        errorMessage = nil
        isUnsupportedLink = false
        savedFiles = []
        savedClipboardURLs = []
        downloadProgress = 0
        downloadedCount = 0
        downloadTotal = 0
        phase = .idle
        source = .link
        destinationFolderURL = destination
    }

    /// Second press on link clears results; otherwise starts parse when possible.
    enum SubmitLinkAction: Equatable {
        case cleared
        case parsing
        case ignored
    }

    @discardableResult
    func submitLinkAction() -> SubmitLinkAction {
        guard source == .link || source == .menu else { return .ignored }
        source = .link
        switch phase {
        case .ready, .finished, .failed, .downloading:
            let destination = destinationFolderURL
            reset()
            destinationFolderURL = destination
            source = .link
            return .cleared
        case .parsing:
            return .ignored
        case .idle:
            break
        }
        guard canParse else { return .ignored }
        Task { await parse() }
        return .parsing
    }

    /// First press / retry loads clipboard; second press while ready clears.
    enum SubmitClipboardAction: Equatable {
        case cleared
        case loaded
        case failed
        case ignored
    }

    @discardableResult
    func submitClipboardAction() -> SubmitClipboardAction {
        if source == .clipboard {
            switch phase {
            case .ready, .finished, .downloading:
                let destination = destinationFolderURL
                reset()
                destinationFolderURL = destination
                source = .clipboard
                return .cleared
            case .failed, .idle:
                // Empty / idle → read clipboard again immediately.
                return loadClipboard()
            case .parsing:
                return .ignored
            }
        }
        return loadClipboard()
    }

    @discardableResult
    func loadClipboard() -> SubmitClipboardAction {
        source = .clipboard
        errorMessage = nil
        isUnsupportedLink = false
        assets = []
        clipboardItems = []
        selectedIDs = []
        hiddenPreviewIDs = []
        savedFiles = []
        savedClipboardURLs = []
        downloadProgress = 0
        downloadedCount = 0
        downloadTotal = 0

        do {
            let items = try ClipboardMediaReader.read()
            withAnimation(phaseAnimation) {
                clipboardItems = items
                selectedIDs = Set(items.map(\.id))
                hiddenPreviewIDs = []
                if items.isEmpty {
                    fail(ClipboardMediaReaderError.empty)
                } else {
                    phase = .ready
                }
            }
            return phase == .ready ? .loaded : .failed
        } catch {
            withAnimation(phaseAnimation) {
                fail(error)
            }
            return .failed
        }
    }

    private func reopenForEditing() {
        guard phase == .finished else { return }
        phase = .ready
        savedFiles = []
        savedClipboardURLs = []
    }

    private func fail(_ error: Error) {
        phase = .failed
        isUnsupportedLink = (error as? SocialPostParserError) == .unsupportedURL
        errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        if isUnsupportedLink {
            scheduleUnsupportedLinkDismiss()
        } else {
            cancelUnsupportedDismiss()
        }
    }

    private func scheduleUnsupportedLinkDismiss() {
        cancelUnsupportedDismiss()
        unsupportedDismissTask = Task { @MainActor in
            try? await Task.sleep(
                nanoseconds: DesignTokens.importUnsupportedDismissDelayNanoseconds
            )
            guard !Task.isCancelled else { return }
            guard phase == .failed, isUnsupportedLink else { return }
            withAnimation(phaseAnimation) {
                returnToEmptyLinkField()
            }
        }
    }

    private func cancelUnsupportedDismiss() {
        unsupportedDismissTask?.cancel()
        unsupportedDismissTask = nil
    }
}
