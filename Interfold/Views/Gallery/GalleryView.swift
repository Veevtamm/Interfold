import SwiftUI

struct GalleryView: View {
    @ObservedObject var session: AppSession
    @ObservedObject private var importSession: ImportSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// AppKit chrome fields — plain `@State`, not `@FocusState` (no `.focused()`; FocusState resets and steals typing).
    @State private var isSearchFocused = false
    @State private var isImportLinkFocused = false
    @State private var cellOptions: CellOptionsPresentation?
    /// Last import phase, so the macOS 13 `onChange` can see the previous value.
    @State private var trackedImportPhase: ImportSession.Phase = .idle

    private struct CellOptionsPresentation: Equatable {
        let item: MediaItem
        /// AppKit window coordinates (origin bottom-left).
        let windowPoint: CGPoint
    }

    init(session: AppSession) {
        self.session = session
        _importSession = ObservedObject(wrappedValue: session.importSession)
        _trackedImportPhase = State(initialValue: session.importSession.phase)
    }

    var body: some View {
        GeometryReader { geo in
            let layout = session.layout
            let side = layout.cellSide(forContainerWidth: geo.size.width)
            let columns = Array(
                repeating: GridItem(.fixed(side), spacing: layout.gutter),
                count: layout.columns
            )
            // Looking up / Save Folder / clipboard sit on the chrome row (`4666:642` / `4666:751`).
            let importMaxHeight = max(
                geo.size.height
                    - DesignTokens.chromeTopInset
                    - DesignTokens.chromeCornerInset,
                120
            )

            ZStack(alignment: .top) {
                session.theme.background
                    .contentShape(Rectangle())

                if session.folderURL != nil {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: layout.gutter) {
                            ForEach(session.visibleItems) { item in
                                GalleryCell(
                                    item: item,
                                    onOpen: {
                                        closeCellOptions()
                                        session.openViewer(item)
                                    },
                                    onOptions: { windowPoint in
                                        openCellOptions(item: item, windowPoint: windowPoint)
                                    }
                                )
                                .id(item.id)
                                .frame(width: side, height: side)
                            }
                        }
                        .padding(.horizontal, layout.margin)
                        .padding(.top, DesignTokens.galleryContentTopInset)
                        .padding(.bottom, DesignTokens.galleryContentBottomInset)
                    }
                    .scrollIndicators(.never)
                    // Keep grid inserts/layout jumps unanimated.
                    .transaction { $0.animation = nil }
                }

                if session.folderURL == nil {
                    FirstOpenOverlay()
                        .transition(.opacity)
                } else if session.mediaIndex.isEmpty && !session.scanProgress.isFinished {
                    scanningOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                } else if session.mediaIndex.isEmpty && session.scanProgress.isFinished {
                    emptyFolderOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                } else if !session.mediaIndex.isEmpty && session.visibleItems.isEmpty
                    && !session.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    noSearchMatchesOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if session.folderURL != nil, !session.scanProgress.isFinished {
                    Text(scanLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(session.theme.text.opacity(0.7))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(session.theme.chromeFill.opacity(0.9))
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeCorner, style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(.trailing, DesignTokens.chromeCornerInset)
                        .padding(.bottom, DesignTokens.chromeCornerInset)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if let cellOptions {
                    cellOptionsOverlay(
                        presentation: cellOptions,
                        containerSize: geo.size
                    )
                }
            }
            .animation(overlayAnimation, value: session.folderURL == nil)
            .animation(overlayAnimation, value: session.scanProgress.isFinished)
            .animation(overlayAnimation, value: session.mediaIndex.isEmpty)
            .animation(overlayAnimation, value: cellOptions != nil)
            .galleryChromeLayer(
                session: session,
                importMaxHeight: importMaxHeight,
                isSearchFocused: $isSearchFocused,
                isImportLinkFocused: $isImportLinkFocused,
                onDismissTransientUI: {
                    if cellOptions != nil {
                        closeCellOptions()
                        return true
                    }
                    return false
                },
                hasTransientUI: cellOptions != nil
            ) {
                galleryTrailingChrome
            }
        }
        .onChange(of: session.isSearchOpen) { open in
            if open {
                closeCellOptions()
                // Focus after chromeField morph — focusing mid-transition flashes the field editor.
                let delay = DesignTokens.prefersReducedMotion
                    ? 0
                    : DesignTokens.panelFadeDuration
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard session.isSearchOpen else { return }
                    isSearchFocused = true
                }
            } else {
                isSearchFocused = false
            }
        }
        .onChange(of: session.isImportOpen) { open in
            if open {
                closeCellOptions()
            }
            if !open {
                isImportLinkFocused = false
            }
        }
        .onChange(of: session.openPanel) { _ in
            if session.openPanel != nil {
                closeCellOptions()
            }
        }
        .onChange(of: importSession.phase) { phase in
            let previous = trackedImportPhase
            trackedImportPhase = phase
            // After unsupported chip dismiss → empty field; restore focus.
            guard previous == .failed, phase == .idle,
                  importSession.source == .link, session.isImportOpen else { return }
            DispatchQueue.main.async {
                isImportLinkFocused = true
            }
        }
    }

    @ViewBuilder
    private func cellOptionsOverlay(
        presentation: CellOptionsPresentation,
        containerSize: CGSize
    ) -> some View {
        let offset = DesignTokens.galleryOptionsCursorOffset
        let panelWidth = DesignTokens.gallerySettingsPanelWidth
        // Approx panel height: Reveal + Copy; + Search for stills (no Original size).
        let rowCount: CGFloat = presentation.item.kind == .video ? 2 : 3
        let panelHeight =
            DesignTokens.chromeShellPadding * 2
            + DesignTokens.gallerySettingsSortRowHeight * rowCount
            + DesignTokens.gallerySettingsSortGap * max(rowCount - 1, 0)
        // Window Y is bottom-up; SwiftUI Y is top-down. Menu top-left ≈ slightly left & below cursor.
        let rawX = presentation.windowPoint.x - offset
        let rawY = containerSize.height - presentation.windowPoint.y + offset
        let origin = CGPoint(
            x: min(max(0, rawX), max(0, containerSize.width - panelWidth)),
            y: min(max(0, rawY), max(0, containerSize.height - panelHeight))
        )

        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    closeCellOptions()
                }

            ViewerOptionsPanel(
                showsOriginalSizeOption: false,
                showsSearchInInternetOption: presentation.item.kind != .video,
                showsShortcuts: false,
                onRevealInFinder: {
                    MediaActions.revealInFinder(presentation.item)
                    closeCellOptions()
                },
                onSearchInInternet: {
                    MediaActions.searchInInternet(presentation.item)
                    closeCellOptions()
                },
                onCopyMedia: {
                    MediaActions.copyToPasteboard(presentation.item)
                    closeCellOptions()
                }
            )
            .background {
                HoverSlopDismissTracker(
                    slopX: DesignTokens.galleryOptionsHoverSlopX,
                    slopY: DesignTokens.galleryOptionsHoverSlopY,
                    onDismiss: { closeCellOptions() }
                )
                .allowsHitTesting(false)
            }
            .offset(x: origin.x, y: origin.y)
            .transition(.chromePanel(anchor: .topTrailing))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openCellOptions(item: MediaItem, windowPoint: CGPoint) {
        DesignTokens.withoutAnimation {
            session.closeOpenPanel()
        }
        withAnimation(overlayAnimation) {
            cellOptions = CellOptionsPresentation(item: item, windowPoint: windowPoint)
        }
    }

    private func closeCellOptions() {
        guard cellOptions != nil else { return }
        withAnimation(overlayAnimation) {
            cellOptions = nil
        }
    }

    private var overlayAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.panelFadeDuration,
            reduceMotion: reduceMotion
        )
    }

    /// Add menu / option swap — same budget as Path morph.
    private var addChromeAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.pathMorphDuration,
            reduceMotion: reduceMotion
        )
    }

    /// Figma Gallery 4546:4 / Add menu / link / clipboard.
    /// Menu chips beside `+`; choosing link/clipboard fades those chips and
    /// crossfades the `+` glyph to link / clipboard (same blur swap as hover → ✕).
    private var galleryTrailingChrome: some View {
        HStack(spacing: DesignTokens.chromeChipGap) {
            addChrome

            HStack(spacing: 0) {
                if session.isSearchOpen {
                    GallerySearchField(
                        text: Binding(
                            get: { session.searchQuery },
                            set: { session.setSearchQuery($0) }
                        ),
                        isFocused: $isSearchFocused
                    )
                    // Opacity only — AppKit NSTextField flickers under scale morph.
                    .transition(.opacity)
                }

                ChromeShellButton(
                    systemName: "magnifyingglass",
                    isSelected: session.isSearchOpen,
                    selectedHoverSystemName: "xmark",
                    hoverResetToken: session.isSearchOpen
                ) {
                    session.toggleSearch()
                    if !session.isSearchOpen {
                        isSearchFocused = false
                    }
                }
            }

            ChromeShellButton(
                systemName: "square.grid.3x2",
                isSelected: session.isGallerySettingsOpen,
                selectedHoverSystemName: "xmark",
                hoverResetToken: session.isSearchOpen
            ) {
                session.toggleGallerySettings()
            }
        }
        .animation(addChromeAnimation, value: session.isImportOpen)
        .animation(addChromeAnimation, value: importSession.source)
        .animation(addChromeAnimation, value: importSession.phase)
        .animation(overlayAnimation, value: session.isSearchOpen)
    }

    private var addSlotSystemName: String {
        guard session.isImportOpen else { return "plus" }
        switch importSession.source {
        case .menu: return "plus"
        case .link: return "link"
        case .clipboard: return "doc.on.clipboard"
        }
    }

    private var addChromeSpacing: CGFloat {
        if session.isImportOpen, importSession.source == .menu {
            return DesignTokens.chromeChipGap
        }
        return 0
    }

    @ViewBuilder
    private var addChrome: some View {
        HStack(spacing: addChromeSpacing) {
            if session.isImportOpen {
                switch importSession.source {
                case .menu:
                    ChromeShellButton(systemName: "doc.on.clipboard") {
                        animateAdd {
                            _ = importSession.submitClipboardAction()
                        }
                        isImportLinkFocused = false
                    }
                    .transition(.opacity)

                    ChromeShellButton(systemName: "link") {
                        animateAdd {
                            importSession.selectLinkSource()
                        }
                        DispatchQueue.main.asyncAfter(
                            deadline: .now() + (DesignTokens.prefersReducedMotion
                                ? 0
                                : DesignTokens.pathMorphDuration)
                        ) {
                            guard session.isImportOpen,
                                  importSession.source == .link else { return }
                            isImportLinkFocused = true
                        }
                    }
                    .transition(.opacity)

                case .link:
                    // Opacity only — same as Search: AppKit NSTextField pops under scale morph.
                    linkFieldChrome
                        .transition(.opacity)

                case .clipboard:
                    EmptyView()
                }
            }

            ChromeShellButton(
                systemName: addSlotSystemName,
                isSelected: session.isImportOpen,
                selectedHoverSystemName: "xmark",
                hoverResetToken: "\(session.isImportOpen)-\(String(describing: importSession.source))"
            ) {
                if session.isImportOpen {
                    closeAdd()
                } else {
                    animateAdd { session.toggleImport() }
                }
            }
        }
    }

    @ViewBuilder
    private var linkFieldChrome: some View {
        // Figma `4666:498` / `4666:642`: field+Return → Looking up / error chip; 6px before link.
        if importSession.phase == .idle {
            HStack(spacing: 0) {
                GalleryImportLinkField(
                    text: Binding(
                        get: { importSession.linkText },
                        set: { importSession.linkText = $0 }
                    ),
                    isFocused: $isImportLinkFocused,
                    onSubmit: { submitImportLink() }
                )

                ChromeShellButton(
                    systemName: "return",
                    isEnabled: importSession.canParse
                ) {
                    submitImportLink()
                }
            }
            .padding(.trailing, DesignTokens.importPanelGap)
        } else if importSession.phase == .parsing {
            GalleryImportStatusChip(kind: .lookingUp)
                .padding(.trailing, DesignTokens.importPanelGap)
        } else if importSession.isUnsupportedLink {
            GalleryImportStatusChip(kind: .unsupportedLink)
                .padding(.trailing, DesignTokens.importPanelGap)
        }
    }

    private func animateAdd(_ updates: () -> Void) {
        if let addChromeAnimation {
            withAnimation(addChromeAnimation, updates)
        } else {
            updates()
        }
    }

    private func closeAdd() {
        animateAdd {
            session.closeImport()
            isImportLinkFocused = false
        }
    }

    private func submitImportLink() {
        let destination = importSession.destinationFolderURL ?? session.folderURL
        switch importSession.submitLinkAction() {
        case .cleared:
            importSession.destinationFolderURL = destination
            isImportLinkFocused = true
        case .parsing:
            isImportLinkFocused = false
        case .ignored:
            break
        }
    }

    private var scanLabel: String {
        "Scanning · \(session.scanProgress.mediaFound) media"
    }

    private var scanningOverlay: some View {
        Text("Looking for media…")
            .appFont(DesignTokens.pathFontSize)
            .foregroundStyle(session.theme.text.opacity(0.6))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyFolderOverlay: some View {
        Text("No images, GIFs, or videos found")
            .appFont(DesignTokens.pathFontSize)
            .foregroundStyle(session.theme.text.opacity(0.6))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noSearchMatchesOverlay: some View {
        Text("No matches")
            .appFont(DesignTokens.pathFontSize)
            .foregroundStyle(session.theme.text.opacity(0.6))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
