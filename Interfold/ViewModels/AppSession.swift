import Combine
import Foundation
import AppKit

@MainActor
final class AppSession: ObservableObject {
    enum Mode: Equatable {
        case gallery
        case viewer(MediaItem)
    }

    @Published var mode: Mode = .gallery
    @Published var folderURL: URL?
    @Published var folderName: String = "—"
    /// Thin forward to `galleryIndex` so gallery call sites keep `session.mediaIndex`.
    var mediaIndex: MediaIndex {
        get { galleryIndex.mediaIndex }
        set { galleryIndex.mediaIndex = newValue }
    }
    var scanProgress: ScanProgress {
        get { galleryIndex.scanProgress }
        set { galleryIndex.scanProgress = newValue }
    }
    @Published var layout = GalleryLayoutSettings.default
    @Published var sortMode: GallerySortMode = .folder
    /// Asc / Desc for the current sort mode. Figma default: Desc.
    @Published var sortOrder: GallerySortOrder = .descending
    /// Filename filter for gallery + viewer neighbors. Empty = all items.
    @Published var searchQuery: String = "" {
        didSet { refreshVisibleItems() }
    }
    /// Cached gallery / viewer-neighbor list (invalidated with `mediaIndex` / `searchQuery`).
    @Published private(set) var visibleItems: [MediaItem] = []
    @Published var theme: AppTheme = .light
    @Published var isAccessingSecurityScope = false

    // MARK: Chrome panels (Figma app / gallery / search / import / path)

    @Published private(set) var openPanel: ChromePanel?
    /// Recently opened folders for Path menu (bookmark-backed).
    @Published var recentFolders: [RecentFolderRecord] = []
    /// Gallery GIF/video mute previews. Figma default: Off.
    @Published var autoplayEnabled = false
    /// Path / Add / Search / Grid / Settings chrome. Figma default: Show.
    @Published var chromeVisible = true
    /// Hover/press UI sounds. Figma default: On.
    @Published var soundsEnabled = true
    /// macOS window fullscreen — Path leading collapses to 12 (no traffic-lights band).
    @Published var isWindowFullScreen = false
    /// False while the app is in the background — gallery autoplay must stop.
    @Published private(set) var isAppActive = true

    /// Social import mechanism for UI (parse → select → download). No chrome here.
    let importSession = ImportSession()
    /// Effect drafts / live preview / export gate.
    let effects = EffectsWorkspace()
    /// Folder scan + FSEvents watcher + media index.
    let galleryIndex = GalleryIndexController()

    private var activationObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var effectsObservation: AnyCancellable?
    private var galleryIndexObservation: AnyCancellable?

    var isAppSettingsOpen: Bool { openPanel == .appSettings }
    var isGallerySettingsOpen: Bool { openPanel == .gallerySettings }
    var isSearchOpen: Bool { openPanel == .search }
    var isImportOpen: Bool { openPanel == .importLink }
    var isPathMenuOpen: Bool { openPanel == .pathMenu }
    var isViewerOptionsOpen: Bool { openPanel == .viewerOptions }
    var isImageDitheringOpen: Bool { openPanel?.effectsDestination == .dithering }
    var isHalftoneDotsOpen: Bool { openPanel?.effectsDestination == .halftone }
    var isEffectsChromeOpen: Bool { openPanel?.isEffects == true }
    var isAnyPanelOpen: Bool { openPanel != nil }

    init() {
        let prefs = UserPreferencesStore.load()
        theme = prefs.theme
        soundsEnabled = prefs.soundsEnabled
        autoplayEnabled = prefs.autoplayEnabled
        chromeVisible = prefs.chromeVisible
        layout.columns = prefs.columnCount
        sortMode = prefs.sortMode
        sortOrder = prefs.sortOrder
        UISoundPlayer.isEnabled = prefs.soundsEnabled
        GalleryPlaybackCoordinator.shared.setColumns(layout.columns)
        recentFolders = BookmarkStore.loadRecent()
        refreshVisibleItems()
        effectsObservation = effects.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        galleryIndexObservation = galleryIndex.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        galleryIndex.onMediaIndexChange = { [weak self] in
            self?.refreshVisibleItems()
        }
        galleryIndex.onRememberFolder = { [weak self] url, count in
            self?.rememberFolderAsync(url: url, mediaCount: count)
        }
        galleryIndex.openViewerItemID = { [weak self] in
            guard case .viewer(let item) = self?.mode else { return nil }
            return item.id
        }
        galleryIndex.onViewerItemMissing = { [weak self] in
            DesignTokens.withoutAnimation {
                if case .viewer = self?.mode {
                    self?.mode = .gallery
                }
            }
        }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isAppActive = true
                self?.refreshGalleryIfFolderChangedOnDisk()
            }
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isAppActive = false
            }
        }
    }

    deinit {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
    }

    /// Opens `panel`, or closes it if already open. Closes any other panel.
    func togglePanel(_ panel: ChromePanel) {
        setOpenPanel(openPanel == panel ? nil : panel)
    }

    /// Sets the single open chrome panel. `nil` closes all.
    /// First open: only app settings / path menu — no search, import, grid, viewer options.
    func setOpenPanel(_ panel: ChromePanel?) {
        if let panel, folderURL == nil {
            switch panel {
            case .appSettings, .pathMenu:
                break
            case .gallerySettings, .search, .importLink, .viewerOptions, .effects:
                return
            }
        }

        guard openPanel != panel else { return }
        let previous = openPanel

        if previous == .importLink, panel != .importLink {
            importSession.reset()
            useOpenFolderAsImportDestination()
        }

        // Closing Search clears the filename filter (panel gone → no visible query).
        if previous == .search, panel != .search {
            searchQuery = ""
        }

        if panel == .importLink {
            useOpenFolderAsImportDestination()
        }

        // Leaving Effects chrome entirely clears live previews + effect drafts.
        let wasEffects = previous?.isEffects == true
        let staysEffects = panel?.isEffects == true
        if wasEffects && !staysEffects {
            effects.clearPreviews()
        }

        openPanel = panel
        if panel != nil {
            chromeVisible = true
            persistPreferences()
        }
    }

    func toggleAppSettings() { togglePanel(.appSettings) }
    func toggleGallerySettings() { togglePanel(.gallerySettings) }
    func toggleSearch() { togglePanel(.search) }
    func toggleImport() { togglePanel(.importLink) }
    func togglePathMenu() { togglePanel(.pathMenu) }
    func toggleViewerOptions() { togglePanel(.viewerOptions) }

    /// Effects chip: open list, or close Effects chrome (clears preview).
    func toggleEffects() {
        if isEffectsChromeOpen {
            setOpenPanel(nil)
        } else {
            setOpenPanel(.effects(.list))
        }
    }

    /// Open Image Dithering settings + live preview (list row / ⌘D).
    /// Chrome morph timing lives in `EffectsChromePanel`, not here.
    func openImageDithering() {
        effects.activateDitheringPreview()
        setOpenPanel(.effects(.dithering))
    }

    /// ⌘D: toggle dither settings; opening activates preview.
    func toggleImageDithering() {
        if isImageDitheringOpen {
            setOpenPanel(nil)
        } else {
            openImageDithering()
        }
    }

    /// Open Halftone Dots settings + live preview (list row / ⌘H).
    func openHalftoneDots() {
        effects.activateHalftonePreview()
        setOpenPanel(.effects(.halftone))
    }

    /// ⌘H: toggle Halftone Dots settings.
    func toggleHalftoneDots() {
        if isHalftoneDotsOpen {
            setOpenPanel(nil)
        } else {
            openHalftoneDots()
        }
    }

    /// Header ✕ on effect settings — back to Effects list; clears live preview.
    func backToEffectsList() {
        effects.clearPreviews()
        setOpenPanel(.effects(.list))
    }

    func clearEffectPreviews() {
        effects.clearPreviews()
    }

    func setAppSettingsOpen(_ open: Bool) {
        setPanel(.appSettings, open: open)
    }

    func setGallerySettingsOpen(_ open: Bool) {
        setPanel(.gallerySettings, open: open)
    }

    func setSearchOpen(_ open: Bool) {
        setPanel(.search, open: open)
    }

    func setImportOpen(_ open: Bool) {
        setPanel(.importLink, open: open)
    }

    func setPathMenuOpen(_ open: Bool) {
        setPanel(.pathMenu, open: open)
    }

    func closeImport() {
        if openPanel == .importLink {
            setOpenPanel(nil)
        } else {
            importSession.reset()
            useOpenFolderAsImportDestination()
        }
    }

    /// Closes whatever panel is open (Escape). Returns true if a panel was closed.
    @discardableResult
    func closeOpenPanel() -> Bool {
        guard openPanel != nil else { return false }
        setOpenPanel(nil)
        return true
    }

    /// Changes gallery / viewer neighbor criterion (`GallerySortMode`). Direction: `sortOrder`.
    /// Random: selecting again reshuffles.
    func setSortMode(_ mode: GallerySortMode) {
        if sortMode == mode {
            if mode == .random {
                applySort()
            }
            return
        }
        sortMode = mode
        applySort()
        persistPreferences()
    }

    /// Asc ↔ Desc (Figma Order / Tab). Re-applies current sort mode.
    /// Random: reverses the current shuffle instead of reshuffling.
    func setSortOrder(_ order: GallerySortOrder) {
        guard sortOrder != order else { return }
        sortOrder = order
        if sortMode == .random, !mediaIndex.isEmpty {
            var index = mediaIndex
            index.reverseOrder()
            DesignTokens.withoutAnimation {
                mediaIndex = index
            }
        } else {
            applySort()
        }
        persistPreferences()
    }

    func toggleSortOrder() {
        setSortOrder(sortOrder.toggled)
    }

    /// Filters gallery by filename substring (`localizedStandardContains`). Empty clears filter.
    func setSearchQuery(_ query: String) {
        guard searchQuery != query else { return }
        let previousIDs = visibleItems.map(\.id)
        searchQuery = query
        if visibleItems.map(\.id) != previousIDs {
            UISoundPlayer.playHover()
        }
    }

    /// Light / dark appearance. UI binds; colors via `session.theme` / `EnvironmentValues.appTheme`.
    func setTheme(_ theme: AppTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        persistPreferences()
    }

    func setColumnCount(_ columns: Int) {
        let clamped = min(
            max(columns, DesignTokens.columnCountMin),
            DesignTokens.columnCountMax
        )
        guard layout.columns != clamped else { return }
        layout.columns = clamped
        GalleryPlaybackCoordinator.shared.setColumns(clamped)
        persistPreferences()
    }

    func adjustColumnCount(by delta: Int) {
        setColumnCount(layout.columns + delta)
    }

    func setAutoplayEnabled(_ enabled: Bool) {
        guard autoplayEnabled != enabled else { return }
        autoplayEnabled = enabled
        persistPreferences()
        if !enabled {
            GalleryPlaybackCoordinator.shared.releaseAll()
        }
    }

    func setChromeVisible(_ visible: Bool) {
        guard chromeVisible != visible else { return }
        chromeVisible = visible
        if !visible {
            setOpenPanel(nil)
        }
        persistPreferences()
    }

    func setSoundsEnabled(_ enabled: Bool) {
        guard soundsEnabled != enabled else { return }
        soundsEnabled = enabled
        UISoundPlayer.isEnabled = enabled
        persistPreferences()
    }

    func toggleAutoplay() {
        setAutoplayEnabled(!autoplayEnabled)
    }

    func toggleChromeVisible() {
        setChromeVisible(!chromeVisible)
    }

    func toggleTheme() {
        setTheme(theme == .light ? .dark : .light)
    }

    func toggleSounds() {
        setSoundsEnabled(!soundsEnabled)
    }

    func openFolder() {
        setPathMenuOpen(false)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"
        panel.message = "Choose a folder to browse as a gallery"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Let NSOpenPanel dismiss on this run-loop turn before session work.
        DispatchQueue.main.async { [weak self] in
            self?.beginSession(with: url, saveBookmark: true)
        }
    }

    /// Opens a folder from the Path recent list (Figma `4606:6206`).
    func openRecentFolder(_ record: RecentFolderRecord) {
        setPathMenuOpen(false)
        guard let resolved = BookmarkStore.resolve(record.bookmark) else {
            recentFolders = BookmarkStore.remove(path: record.path)
            return
        }
        beginSession(with: resolved.url, saveBookmark: true)
    }

    /// Removes a folder from recent history. If it was the open folder, clears the gallery (first-open).
    func removeRecentFolder(_ record: RecentFolderRecord) {
        let wasCurrent = folderURL?.standardizedFileURL.path == record.path
        recentFolders = BookmarkStore.remove(path: record.path)
        UISoundPlayer.playHover()
        if wasCurrent {
            clearFolderSession()
        }
    }

    /// Back to empty gallery / first-open overlay (no folder selected).
    func clearFolderSession() {
        galleryIndex.cancelScanAndReset()
        endSecurityScope()
        folderURL = nil
        folderName = "—"
        mode = .gallery
        searchQuery = ""
        setOpenPanel(nil)
        importSession.destinationFolderURL = nil
        importSession.reset()
    }

    /// Opens a folder dropped onto the window (Finder drag-and-drop).
    @discardableResult
    func openDroppedURLs(_ urls: [URL]) -> Bool {
        guard let url = urls.first?.standardizedFileURL else { return false }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return false
        }

        beginSession(with: url, saveBookmark: true)
        return true
    }

    func restoreBookmarkIfPossible() {
        recentFolders = BookmarkStore.loadRecent()
        guard let data = BookmarkStore.load(),
              let resolved = BookmarkStore.resolve(data) else { return }
        beginSession(with: resolved.url, saveBookmark: resolved.isStale)
    }

    func beginSession(with url: URL, saveBookmark: Bool) {
        let previousPath = folderURL?.standardizedFileURL.path
        let newPath = url.standardizedFileURL.path
        let folderChanged = previousPath != newPath

        galleryIndex.stopWatcher()
        endSecurityScope()
        let accessing = url.startAccessingSecurityScopedResource()
        isAccessingSecurityScope = accessing
        folderURL = url
        folderName = url.lastPathComponent
        mode = .gallery
        // Drop old cells before clearing search so visibleItems never mixes
        // previous folder + empty query for a frame.
        if folderChanged {
            DesignTokens.withoutAnimation {
                mediaIndex = .empty
            }
        }
        searchQuery = ""
        // Match clearFolderSession: don't keep Search/Import/Grid/Effects over a new root.
        if folderChanged {
            setOpenPanel(nil)
        } else {
            setPathMenuOpen(false)
        }
        importSession.destinationFolderURL = url
        importSession.reset()

        if saveBookmark {
            rememberFolderAsync(url: url, mediaCount: 0)
        }

        galleryIndex.startWatcher(root: url) { [weak self] in
            self?.handleExternalFolderChange()
        }
        startScan(root: url)
    }

    /// ⌘V in gallery: social link → parse flow; otherwise media from pasteboard.
    func pasteClipboardImport() {
        guard folderURL != nil else { return }
        if openPanel != .importLink {
            setOpenPanel(.importLink)
        }

        if let link = ClipboardMediaReader.supportedSocialLink() {
            importSession.selectLinkSource()
            importSession.linkText = link
            Task { await importSession.parse() }
            return
        }

        _ = importSession.loadClipboard()
    }

    /// Parse → user selects in UI → call this to save and rescan gallery.
    /// Dismiss-after-success animation lives in `GalleryImportPanel`.
    @discardableResult
    func downloadSelectedImports(
        options: RemoteMediaDownloader.Options = .init()
    ) async -> [RemoteMediaDownloader.SavedFile] {
        if importSession.destinationFolderURL == nil {
            useOpenFolderAsImportDestination()
        }
        let saved = await importSession.download(options: options)
        if !saved.isEmpty {
            if let root = folderURL {
                startScan(root: root)
            }
            UISoundPlayer.playHover()
        }
        return saved
    }

    /// Clipboard → Save into destination folder and rescan gallery.
    @discardableResult
    func saveClipboardImports() async -> [URL] {
        if importSession.destinationFolderURL == nil {
            useOpenFolderAsImportDestination()
        }
        let saved = await importSession.saveClipboard()
        if !saved.isEmpty {
            if let root = folderURL {
                startScan(root: root)
            }
            UISoundPlayer.playHover()
        }
        return saved
    }

    /// Each new Add session starts in the open gallery folder (chip can override until close).
    private func useOpenFolderAsImportDestination() {
        importSession.destinationFolderURL = folderURL
    }

    /// Destination folder for social import (defaults to open gallery folder).
    func chooseImportDestinationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose a folder to save imported media"
        if let current = importSession.destinationFolderURL ?? folderURL {
            panel.directoryURL = current
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        DispatchQueue.main.async { [weak self] in
            self?.importSession.destinationFolderURL = url
        }
    }

    /// Quiet external rescan of the open folder (FSEvents). Keeps the grid; no Scanning chip.
    func refreshGalleryQuietly() {
        guard let root = folderURL else { return }
        galleryIndex.refreshQuietly(
            root: root,
            sortMode: sortMode,
            sortOrder: sortOrder,
            columns: layout.columns
        )
    }

    /// FSEvents / app activation: files changed outside the app while this folder is open.
    private func handleExternalFolderChange() {
        galleryIndex.handleExternalChange(
            root: folderURL,
            sortMode: sortMode,
            sortOrder: sortOrder,
            columns: layout.columns
        )
    }

    /// Backup when FSEvents is deferred: returning to Interfold flushes the stream.
    private func refreshGalleryIfFolderChangedOnDisk() {
        galleryIndex.flushWatcher()
    }

    func openViewer(_ item: MediaItem) {
        mode = .viewer(item)
    }

    func closeViewer() {
        guard case .viewer = mode else { return }
        // Instant — gallery stays mounted; don't inherit panel/press animation transactions.
        DesignTokens.withoutAnimation {
            mode = .gallery
            if openPanel?.isEffects == true {
                openPanel = nil
            }
            clearEffectPreviews()
        }
    }

    @discardableResult
    func showNeighbor(delta: Int) -> Bool {
        guard case .viewer(let current) = mode else { return false }
        guard let next = mediaIndex.neighbor(of: current.id, delta: delta, in: visibleItems) else {
            return false
        }
        mode = .viewer(next)
        return true
    }

    private func setPanel(_ panel: ChromePanel, open: Bool) {
        if open {
            setOpenPanel(panel)
        } else if openPanel == panel {
            setOpenPanel(nil)
        }
    }

    private func refreshVisibleItems() {
        visibleItems = mediaIndex.items(matchingFilename: searchQuery)
    }

    private func persistPreferences() {
        UserPreferencesStore.save(
            .init(
                theme: theme,
                soundsEnabled: soundsEnabled,
                autoplayEnabled: autoplayEnabled,
                chromeVisible: chromeVisible,
                columnCount: layout.columns,
                sortMode: sortMode,
                sortOrder: sortOrder
            )
        )
    }

    private func startScan(root: URL, quiet: Bool = false) {
        galleryIndex.startScan(
            root: root,
            quiet: quiet,
            sortMode: sortMode,
            sortOrder: sortOrder,
            columns: layout.columns
        )
    }

    private func applySort() {
        guard let root = folderURL else { return }
        galleryIndex.applySort(root: root, sortMode: sortMode, sortOrder: sortOrder)
    }

    /// Bookmark + UserDefaults off the main thread (makeBookmark can stall large folders).
    private func rememberFolderAsync(url: URL, mediaCount: Int) {
        Task.detached(priority: .utility) {
            let recent = BookmarkStore.remember(url: url, mediaCount: mediaCount)
            await MainActor.run { [weak self] in
                self?.recentFolders = recent
            }
        }
    }

    private func endSecurityScope() {
        if isAccessingSecurityScope, let url = folderURL {
            url.stopAccessingSecurityScopedResource()
        }
        isAccessingSecurityScope = false
    }
}
