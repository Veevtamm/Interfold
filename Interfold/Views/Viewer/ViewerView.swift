import AppKit
import SwiftUI

/// Figma Viewer — Image (`4606:6321`). Options panel: `4606:24547`.
struct ViewerView: View {
    @ObservedObject var session: AppSession
    let item: MediaItem
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    /// Pan at drag start — so translation accumulates correctly.
    @State private var panAnchor: CGSize = .zero
    /// Cached so chrome / Path morph session updates don't reload from disk (flicker).
    @State private var stillImage: NSImage?
    /// Options «Original size» / Z — no width/height clamp; drag + scroll zoom.
    @State private var showsOriginalSize = false
    @State private var isDraggingOriginal = false
    @State private var isHoveringOriginal = false
    /// Cursor in original-size canvas coords (for zoom-toward-cursor).
    @State private var originalHoverPoint: CGPoint?
    @State private var originalCanvasSize: CGSize = .zero
    /// Space play/pause for GIF / video (video starts paused like system player).
    @State private var isMediaPlaying: Bool

    init(session: AppSession, item: MediaItem) {
        self.session = session
        self.item = item
        _isMediaPlaying = State(initialValue: Self.defaultPlaying(for: item.kind))
    }

    private static let originalZoomMin: CGFloat = 0.1
    private static let originalZoomMax: CGFloat = 8
    /// Scroll delta → zoom factor (trackpad-friendly).
    private static let originalZoomScrollSensitivity: CGFloat = 0.015

    /// Invalidates ViewerInputBinding closures when zoom / original-size / item change.
    private var viewerInputHandlerEpoch: UInt64 {
        var hasher = Hasher()
        hasher.combine(showsOriginalSize)
        hasher.combine(zoom)
        hasher.combine(item.id)
        hasher.combine(isMediaPlaying)
        hasher.combine(session.effects.isEffectPreviewActive)
        return UInt64(truncatingIfNeeded: hasher.finalize())
    }

    private var settingsAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.panelFadeDuration,
            reduceMotion: reduceMotion
        )
    }

    /// Fit ↔ Original size (Options / Z).
    private var originalSizeAnimation: Animation? {
        DesignTokens.uiEaseInOut(
            duration: DesignTokens.pathMorphDuration,
            reduceMotion: reduceMotion
        )
    }

    var body: some View {
        GeometryReader { geo in
            let mediaWidth = max(
                geo.size.width - DesignTokens.viewerMediaHorizontalInset * 2,
                1
            )
            let mediaHeight = max(
                geo.size.height
                    - DesignTokens.viewerMediaTopInset
                    - DesignTokens.viewerMediaBottomInset,
                1
            )

            ZStack {
                session.theme.background

                if showsOriginalSize, item.kind != .video, !session.effects.isEffectPreviewActive {
                    originalSizeMedia
                } else {
                    // Keep original mounted under the effect so toggle on/off
                    // doesn't remount media (blank flash) while Metal catches up.
                    ZStack {
                        mediaContent
                            .allowsHitTesting(!session.effects.isEffectPreviewActive)

                        if session.effects.isImageDitheringPreviewActive {
                            ditheredMedia
                                .transition(.identity)
                        } else if session.effects.isHalftoneDotsPreviewActive {
                            halftonedMedia
                                .transition(.identity)
                        }
                    }
                    .frame(width: mediaWidth, height: mediaHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, DesignTokens.viewerMediaTopInset)
                    .padding(.bottom, DesignTokens.viewerMediaBottomInset)
                    .padding(.horizontal, DesignTokens.viewerMediaHorizontalInset)
                }
            }
            // Overlays keep hit targets to control bounds (not full-window frames).
            .overlay(alignment: .top) {
                if session.chromeVisible {
                    Text(item.fileName)
                        .appFont(DesignTokens.pathFontSize)
                        .foregroundStyle(session.theme.text)
                        .lineLimit(1)
                        .frame(height: DesignTokens.iconSize)
                        .padding(.top, DesignTokens.viewerFilenameTopInset)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if session.chromeVisible {
                    HStack(alignment: .top, spacing: DesignTokens.chromeChipGap) {
                        PathChromeControl(session: session)
                        ChromeShellButton(
                            systemName: "arrow.left",
                            hoverResetToken: session.isPathMenuOpen
                        ) {
                            session.closeViewer()
                        }
                    }
                    // Same curve as Path shell morph — Back slides with chip width.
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
                if session.isViewerOptionsOpen, session.chromeVisible {
                    ViewerOptionsPanel(
                        showsOriginalSizeOption: item.kind != .video,
                        showsSearchInInternetOption: item.kind != .video,
                        onOriginalSize: {
                            toggleOriginalSize()
                            session.closeOpenPanel()
                        },
                        onRevealInFinder: {
                            revealInFinder()
                            session.closeOpenPanel()
                        },
                        onSearchInInternet: {
                            searchInInternet()
                            session.closeOpenPanel()
                        },
                        onCopyMedia: {
                            copyMedia()
                            session.closeOpenPanel()
                        }
                    )
                    .padding(.trailing, DesignTokens.chromeCornerInset)
                    .padding(.top, DesignTokens.gallerySettingsTopInset)
                    .transition(.chromePanel(anchor: .topTrailing))
                }
            }
            .overlay(alignment: .topTrailing) {
                // Same row as chips (Figma). Trailing gutter is layout-only — never
                // `.padding(.trailing)` (that steals Effects ✕ hits).
                if session.isEffectsChromeOpen, session.chromeVisible {
                    HStack(alignment: .top, spacing: 0) {
                        EffectsChromePanel(
                            session: session,
                            onSaveAsNew: { exportActiveEffect(.saveAsNew) },
                            onReplace: { exportActiveEffect(.replace) }
                        )
                        Color.clear
                            .frame(width: DesignTokens.effectsPanelTrailingInset)
                            .allowsHitTesting(false)
                    }
                    .padding(.top, DesignTokens.chromeTopInset)
                    .transition(.chromePanel(anchor: .topTrailing))
                }
            }
            // Chips above the panel overlay so Effects ✕ wins hit-testing.
            .overlay(alignment: .topTrailing) {
                if session.chromeVisible {
                    HStack(spacing: DesignTokens.chromeChipGap) {
                        ChromeShellButton(
                            systemName: "camera.filters",
                            isSelected: session.isEffectsChromeOpen,
                            selectedHoverSystemName: "xmark"
                        ) {
                            if EffectsChipClickGate.shouldIgnoreButtonAction {
                                return
                            }
                            session.toggleEffects()
                        }
                        .overlay {
                            // AppKit monitor backup when same-row SwiftUI drops mouseDown.
                            EffectsChipClickCatcher(isArmed: session.isEffectsChromeOpen) {
                                session.toggleEffects()
                            }
                        }

                        ChromeShellButton(
                            systemName: "ellipsis",
                            isSelected: session.isViewerOptionsOpen,
                            selectedHoverSystemName: "xmark"
                        ) {
                            session.toggleViewerOptions()
                        }
                    }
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
            .overlay(alignment: .bottom) {
                if session.chromeVisible {
                    HStack(spacing: DesignTokens.chromeChipGap) {
                        ChromeShellButton(systemName: "chevron.left") {
                            session.showNeighbor(delta: -1)
                        }
                        ChromeShellButton(systemName: "chevron.right") {
                            session.showNeighbor(delta: 1)
                        }
                    }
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
            // Panels open/close: short ease-out. Effects list↔chip morph lives inside EffectsChromePanel.
            .animation(settingsAnimation, value: session.openPanel)
            .animation(originalSizeAnimation, value: showsOriginalSize)
            // Path morph animates inside PathChromeControl (easeInOut).
            .animation(settingsAnimation, value: session.isWindowFullScreen)
        }
        .viewerInputMonitors(
            handlerEpoch: viewerInputHandlerEpoch,
            onNavigate: { delta in
                session.showNeighbor(delta: delta)
            },
            onClose: {
                DesignTokens.withoutAnimation {
                    if !session.closeOpenPanel() {
                        session.closeViewer()
                    }
                }
            },
            onOriginalSize: { toggleOriginalSize() },
            onRevealInFinder: { revealInFinder() },
            onSearchInInternet: { searchInInternet() },
            onCopyMedia: { copyMedia() },
            onToggleImageDithering: {
                // Keyboard — never animate (Emil / Raycast).
                DesignTokens.withoutAnimation { session.toggleImageDithering() }
            },
            onToggleHalftoneDots: {
                DesignTokens.withoutAnimation { session.toggleHalftoneDots() }
            },
            onTogglePlayback: {
                switch item.kind {
                case .gif, .video:
                    isMediaPlaying.toggle()
                    return true
                case .image:
                    return false
                }
            },
            onOriginalScrollZoom: { delta in
                // Original-size canvas (Z) — scroll zooms; never neighbor-flip.
                if showsOriginalSize, item.kind != .video, !session.effects.isEffectPreviewActive {
                    applyOriginalScrollZoom(delta)
                    return true
                }
                // Fit mode already magnified (pinch) — keep scrolling as zoom.
                if item.kind == .image, zoom > 1 {
                    applyFitScrollZoom(delta)
                    return true
                }
                return false
            }
        )
        .onAppear {
            reloadStillImageIfNeeded()
        }
        .onChange(of: item.id) { _, _ in
            zoom = 1
            pan = .zero
            panAnchor = .zero
            showsOriginalSize = false
            isDraggingOriginal = false
            isHoveringOriginal = false
            originalHoverPoint = nil
            isMediaPlaying = Self.defaultPlaying(for: item.kind)
            refreshOriginalCursor()
            reloadStillImageIfNeeded()
            // New file: drop live effect preview; if settings were open, return to list
            // without a frame where panel destination and preview disagree.
            DesignTokens.withoutAnimation {
                if session.isImageDitheringOpen || session.isHalftoneDotsOpen {
                    session.setOpenPanel(.effects(.list))
                }
                session.clearEffectPreviews()
            }
        }
        .onDisappear {
            session.clearEffectPreviews()
        }
    }

    /// Intrinsic media — no clamp; open-hand cursor, drag to pan, scroll zoom toward cursor.
    private var originalSizeMedia: some View {
        GeometryReader { geo in
            ZStack {
                Color.clear
                    .contentShape(Rectangle())

                originalSizeContent
                    .scaleEffect(zoom, anchor: .center)
                    .offset(pan)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                if !isDraggingOriginal {
                                    isDraggingOriginal = true
                                    refreshOriginalCursor()
                                }
                                pan = CGSize(
                                    width: panAnchor.width + value.translation.width,
                                    height: panAnchor.height + value.translation.height
                                )
                            }
                            .onEnded { _ in
                                panAnchor = pan
                                isDraggingOriginal = false
                                refreshOriginalCursor()
                            }
                    )
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onAppear {
                originalCanvasSize = geo.size
            }
            .onChange(of: geo.size) { _, size in
                originalCanvasSize = size
            }
            .onHover { hovering in
                isHoveringOriginal = hovering
                if !hovering {
                    originalHoverPoint = nil
                }
                refreshOriginalCursor()
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    originalHoverPoint = location
                case .ended:
                    originalHoverPoint = nil
                }
            }
        }
    }

    @ViewBuilder
    private var originalSizeContent: some View {
        switch item.kind {
        case .image:
            if let nsImage = stillImage {
                let size = Self.actualSizePoints(for: nsImage)
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)
            } else {
                Text("Unable to load image")
                    .appFont(DesignTokens.pathFontSize)
                    .foregroundStyle(session.theme.text.opacity(0.6))
            }
        case .gif:
            if let nsImage = stillImage ?? NSImage(contentsOf: item.url) {
                let size = Self.actualSizePoints(for: nsImage)
                AnimatedGIFView(url: item.url, isPlaying: isMediaPlaying)
                    .frame(width: size.width, height: size.height)
                    .onTapGesture { isMediaPlaying.toggle() }
            } else {
                AnimatedGIFView(url: item.url, isPlaying: isMediaPlaying)
                    .onTapGesture { isMediaPlaying.toggle() }
            }
        case .video:
            EmptyView()
        }
    }

    @ViewBuilder
    private var ditheredMedia: some View {
        let source: EffectMediaSource = {
            switch item.kind {
            case .image: return .image(item.url)
            case .gif: return .gif(item.url)
            case .video: return .video(item.url)
            }
        }()
        EffectProcessedMediaView(source: source, effect: .dithering(session.effects.imageDithering))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var halftonedMedia: some View {
        let source: EffectMediaSource = {
            switch item.kind {
            case .image: return .image(item.url)
            case .gif: return .gif(item.url)
            case .video: return .video(item.url)
            }
        }()
        EffectProcessedMediaView(source: source, effect: .halftone(session.effects.halftoneDots))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Pause base GIF/video while an effect preview owns playback (avoids double audio).
    private var baseMediaPlaying: Binding<Bool> {
        Binding(
            get: { isMediaPlaying && !session.effects.isEffectPreviewActive },
            set: { isMediaPlaying = $0 }
        )
    }

    @ViewBuilder
    private var mediaContent: some View {
        switch item.kind {
        case .image:
            zoomableImage
        case .gif:
            AnimatedGIFView(
                url: item.url,
                isPlaying: isMediaPlaying && !session.effects.isEffectPreviewActive
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onTapGesture { isMediaPlaying.toggle() }
        case .video:
            SystemVideoPlayer(url: item.url, isPlaying: baseMediaPlaying)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var zoomableImage: some View {
        Group {
            if let nsImage = stillImage {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(zoom)
                    .offset(pan)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                zoom = max(1, min(value, 8))
                            }
                    )
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                if zoom > 1 {
                                    pan = value.translation
                                }
                            }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Unable to load image")
                    .appFont(DesignTokens.pathFontSize)
                    .foregroundStyle(session.theme.text.opacity(0.6))
            }
        }
    }

    private func reloadStillImageIfNeeded() {
        switch item.kind {
        case .image, .gif:
            stillImage = NSImage(contentsOf: item.url)
        case .video:
            stillImage = nil
        }
    }

    /// GIF autoplays; video starts paused (same as system player chrome).
    private static func defaultPlaying(for kind: MediaKind) -> Bool {
        switch kind {
        case .gif:
            return true
        case .image, .video:
            return false
        }
    }

    /// Preview-style Actual Size: 1 image pixel = 1 screen pixel (not `NSImage.size` points).
    private static func actualSizePoints(for image: NSImage) -> CGSize {
        let pixels = pixelSize(of: image)
        let scale = NSApp.keyWindow?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor
            ?? 2
        let safeScale = max(scale, 1)
        return CGSize(
            width: pixels.width / safeScale,
            height: pixels.height / safeScale
        )
    }

    private static func pixelSize(of image: NSImage) -> CGSize {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return CGSize(width: cgImage.width, height: cgImage.height)
        }
        if let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           rep.pixelsWide > 0,
           rep.pixelsHigh > 0 {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return image.size
    }

    /// Fit (inset clamp) ↔ original (1:1 pixels). Image / GIF only — not video.
    private func toggleOriginalSize() {
        guard item.kind != .video else { return }
        withAnimation(originalSizeAnimation) {
            showsOriginalSize.toggle()
            zoom = 1
            pan = .zero
            panAnchor = .zero
            isDraggingOriginal = false
        }
        if !showsOriginalSize {
            isHoveringOriginal = false
            originalHoverPoint = nil
        }
        refreshOriginalCursor()
    }

    /// Scroll in original-size mode. Zoom toward cursor; scroll up → zoom in.
    private func applyOriginalScrollZoom(_ delta: CGFloat) {
        let factor = exp(delta * Self.originalZoomScrollSensitivity)
        let next = min(Self.originalZoomMax, max(Self.originalZoomMin, zoom * factor))
        guard zoom > 0, abs(next - zoom) > 0.0001 else { return }

        let scaleFactor = next / zoom
        let size = originalCanvasSize
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let cursor = originalHoverPoint ?? center

        // Keep the content point under the cursor fixed while zoom changes.
        // view = center + contentOffset * zoom + pan  →  pan' = c - (c - pan) * (z'/z)
        let cursorFromCenter = CGSize(
            width: cursor.x - center.x,
            height: cursor.y - center.y
        )
        let newPan = CGSize(
            width: cursorFromCenter.width - (cursorFromCenter.width - pan.width) * scaleFactor,
            height: cursorFromCenter.height - (cursorFromCenter.height - pan.height) * scaleFactor
        )
        zoom = next
        pan = newPan
        panAnchor = newPan
    }

    /// Fit-mode scroll zoom (after pinch). Floor at 1 — further scroll-out leaves zoom
    /// mode so neighbor navigation can resume.
    private func applyFitScrollZoom(_ delta: CGFloat) {
        let factor = exp(delta * Self.originalZoomScrollSensitivity)
        let next = min(Self.originalZoomMax, max(1, zoom * factor))
        guard abs(next - zoom) > 0.0001 else { return }
        zoom = next
        if next <= 1 {
            pan = .zero
            panAnchor = .zero
        }
    }

    private func refreshOriginalCursor() {
        if showsOriginalSize, isHoveringOriginal || isDraggingOriginal {
            if isDraggingOriginal {
                NSCursor.closedHand.set()
            } else {
                NSCursor.openHand.set()
            }
        } else {
            NSCursor.arrow.set()
        }
    }

    private func revealInFinder() {
        MediaActions.revealInFinder(item)
    }

    private func searchInInternet() {
        guard item.kind != .video else { return }
        MediaActions.searchInInternet(item)
    }

    private func copyMedia() {
        MediaActions.copyToPasteboard(item)
    }

    private func exportActiveEffect(_ mode: EffectMediaExporter.Mode) {
        guard !session.effects.isEffectExportInFlight else { return }
        let effect: EffectMediaExporter.Effect?
        if session.isHalftoneDotsOpen {
            effect = .halftone(session.effects.halftoneDots)
        } else if session.isImageDitheringOpen {
            effect = .dithering(session.effects.imageDithering)
        } else {
            effect = nil
        }
        guard let effect else { return }

        session.effects.isEffectExportInFlight = true
        let mediaItem = item
        Task { @MainActor in
            defer { session.effects.isEffectExportInFlight = false }
            do {
                _ = try await EffectMediaExporter.export(
                    item: mediaItem,
                    effect: effect,
                    mode: mode
                )
                session.refreshGalleryQuietly()
                if mode == .replace {
                    reloadStillImageIfNeeded()
                }
            } catch {
                NSSound.beep()
            }
        }
    }
}
