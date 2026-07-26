import SwiftUI

/// Gallery chrome overlays: Path, trailing cluster, settings, panels, keyboard monitor.
struct GalleryChromeLayerModifier<Trailing: View>: ViewModifier {
    @ObservedObject var session: AppSession
    @ObservedObject private var importSession: ImportSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var importMaxHeight: CGFloat
    @Binding var isSearchFocused: Bool
    @Binding var isImportLinkFocused: Bool
    /// Returns `true` if a non-chrome overlay (e.g. cell options) was dismissed.
    var onDismissTransientUI: () -> Bool
    /// Cell options etc. — Escape should fire even when `openPanel == nil`.
    var hasTransientUI: Bool
    @ViewBuilder var trailingChrome: () -> Trailing

    init(
        session: AppSession,
        importMaxHeight: CGFloat,
        isSearchFocused: Binding<Bool>,
        isImportLinkFocused: Binding<Bool>,
        onDismissTransientUI: @escaping () -> Bool = { false },
        hasTransientUI: Bool = false,
        @ViewBuilder trailingChrome: @escaping () -> Trailing
    ) {
        self.session = session
        _importSession = ObservedObject(wrappedValue: session.importSession)
        self.importMaxHeight = importMaxHeight
        _isSearchFocused = isSearchFocused
        _isImportLinkFocused = isImportLinkFocused
        self.onDismissTransientUI = onDismissTransientUI
        self.hasTransientUI = hasTransientUI
        self.trailingChrome = trailingChrome
    }

    private var settingsAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.panelFadeDuration,
            reduceMotion: reduceMotion
        )
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                if session.chromeVisible {
                    PathChromeControl(session: session)
                        .animation(
                            DesignTokens.uiEaseInOut(
                                duration: DesignTokens.pathMorphDuration,
                                reduceMotion: reduceMotion
                            ),
                            value: session.isPathMenuOpen
                        )
                        .padding(
                            .leading,
                            DesignTokens.pathLeading(isFullScreen: session.isWindowFullScreen)
                        )
                        .padding(.top, DesignTokens.chromeTopInset)
                }
            }
            .overlay(alignment: .topTrailing) {
                if session.chromeVisible, session.folderURL != nil {
                    trailingChrome()
                        .padding(.trailing, DesignTokens.chromeCornerInset)
                        .padding(.top, DesignTokens.chromeTopInset)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if session.chromeVisible {
                    ChromeShellButton(
                        systemName: "gearshape",
                        isSelected: session.isAppSettingsOpen,
                        selectedHoverSystemName: "xmark"
                    ) {
                        session.toggleAppSettings()
                    }
                    .padding(.leading, DesignTokens.chromeCornerInset)
                    .padding(.bottom, DesignTokens.chromeCornerInset)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if session.isAppSettingsOpen, session.chromeVisible {
                    AppSettingsPanel(session: session)
                        .padding(.leading, DesignTokens.chromeCornerInset)
                        .padding(.bottom, DesignTokens.settingsPanelBottomInset)
                        .transition(.chromePanel(anchor: .bottomLeading))
                }
            }
            .overlay(alignment: .topTrailing) {
                if session.isGallerySettingsOpen, session.chromeVisible, session.folderURL != nil {
                    GallerySettingsPanel(session: session)
                        .padding(.trailing, DesignTokens.chromeCornerInset)
                        .padding(.top, DesignTokens.gallerySettingsTopInset)
                        .transition(.chromePanel(anchor: .topTrailing))
                }
            }
            .overlay(alignment: .topTrailing) {
                if showsImportPanel {
                    GalleryImportPanel(session: session, maxHeight: importMaxHeight)
                        .padding(
                            .trailing,
                            DesignTokens.importPanelTrailingInset
                        )
                        .padding(
                            .top,
                            DesignTokens.chromeTopInset
                        )
                        .padding(.bottom, DesignTokens.chromeCornerInset)
                        .transition(.chromePanel(anchor: .topTrailing))
                }
            }
            .animation(settingsAnimation, value: session.openPanel)
            .animation(settingsAnimation, value: session.isWindowFullScreen)
            .animation(settingsAnimation, value: importSession.phase)
            .animation(settingsAnimation, value: importSession.source)
            .background(
                GalleryKeyboardMonitor(
                    hasOpenFolder: session.folderURL != nil,
                    isAnyPanelOpen: session.isAnyPanelOpen || hasTransientUI,
                    isChromeTextInputActive: session.isSearchOpen || isImportLinkFocused,
                    isActive: {
                        if case .gallery = session.mode { return true }
                        return false
                    }(),
                    actions: GalleryKeyActions(
                        onEscape: {
                            DesignTokens.withoutAnimation {
                                if onDismissTransientUI() {
                                    return
                                }
                                if session.closeOpenPanel() {
                                    isSearchFocused = false
                                    isImportLinkFocused = false
                                }
                            }
                        },
                        onToggleAutoplay: { session.toggleAutoplay() },
                        onToggleChrome: {
                            DesignTokens.withoutAnimation {
                                session.toggleChromeVisible()
                            }
                        },
                        onToggleTheme: { session.toggleTheme() },
                        onToggleSounds: { session.toggleSounds() },
                        onToggleSearch: {
                            session.toggleSearch()
                            if !session.isSearchOpen {
                                isSearchFocused = false
                            }
                        },
                        onToggleGallerySettings: { session.toggleGallerySettings() },
                        onToggleSortOrder: {
                            DesignTokens.withoutAnimation {
                                session.toggleSortOrder()
                            }
                        },
                        onPasteClipboard: {
                            DesignTokens.withoutAnimation {
                                session.pasteClipboardImport()
                            }
                        },
                        onSortFolders: { session.setSortMode(.folder) },
                        onSortName: { session.setSortMode(.name) },
                        onSortDate: { session.setSortMode(.date) },
                        onSortType: { session.setSortMode(.type) },
                        onSortRandom: { session.setSortMode(.random) },
                        onColumnsDecrease: { session.adjustColumnCount(by: -1) },
                        onColumnsIncrease: { session.adjustColumnCount(by: 1) }
                    )
                )
            )
    }

    /// Link Looking up / unsupported live in trailing chrome; panel = results / download / clipboard.
    private var showsImportPanel: Bool {
        guard session.isImportOpen, session.chromeVisible, session.folderURL != nil else {
            return false
        }
        switch importSession.source {
        case .menu:
            return false
        case .clipboard:
            return true
        case .link:
            switch importSession.phase {
            case .idle, .parsing:
                return false
            case .failed:
                return !importSession.isUnsupportedLink
            case .ready, .downloading, .finished:
                return true
            }
        }
    }
}

extension View {
    func galleryChromeLayer<Trailing: View>(
        session: AppSession,
        importMaxHeight: CGFloat,
        isSearchFocused: Binding<Bool>,
        isImportLinkFocused: Binding<Bool>,
        onDismissTransientUI: @escaping () -> Bool = { false },
        hasTransientUI: Bool = false,
        @ViewBuilder trailingChrome: @escaping () -> Trailing
    ) -> some View {
        modifier(
            GalleryChromeLayerModifier(
                session: session,
                importMaxHeight: importMaxHeight,
                isSearchFocused: isSearchFocused,
                isImportLinkFocused: isImportLinkFocused,
                onDismissTransientUI: onDismissTransientUI,
                hasTransientUI: hasTransientUI,
                trailingChrome: trailingChrome
            )
        )
    }
}
