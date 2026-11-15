import SwiftUI

struct GalleryCell: View {
    let item: MediaItem
    let onOpen: () -> Void
    let onOptions: (CGPoint) -> Void

    @EnvironmentObject private var session: AppSession
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var allowedToPlay = false
    @State private var isHovered = false

    var body: some View {
        ZStack {
            Color.clear
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            UISoundPlayer.playPress()
            onOpen()
        }
        .overlay(
            SecondaryClickReader { windowPoint in
                UISoundPlayer.playPress()
                onOptions(windowPoint)
            }
        )
        // Avoid SwiftUI `Button` press dimming (looks like a fade on click).
        .scaleEffect(hoverScale)
        .animation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.galleryHoverDuration,
                reduceMotion: reduceMotion
            ),
            value: isHovered
        )
        .zIndex(isHovered ? 1 : 0)
        .chromeCursor(.pointingHand, enabled: isGalleryMode)
        .onHover { hovering in
            guard isGalleryMode else { return }
            if hovering {
                UISoundPlayer.playHover()
            }
            isHovered = hovering
        }
        .onAppear {
            isVisible = true
            refreshPlayback()
        }
        .onDisappear {
            isVisible = false
            isHovered = false
            releasePlayback()
        }
        .onChange(of: session.autoplayEnabled) { _ in
            if session.autoplayEnabled {
                refreshPlayback()
            } else {
                releasePlayback()
            }
        }
        .onChange(of: session.isAppActive) { active in
            if active {
                refreshPlayback()
            } else {
                releasePlayback()
            }
        }
        .onChange(of: session.mode) { mode in
            if case .gallery = mode {
                refreshPlayback()
            } else {
                // Gallery stays mounted under Viewer — clear hover/cursor manually.
                isHovered = false
                releasePlayback()
            }
        }
        .onChange(of: isHovered) { _ in
            refreshPlayback()
        }
    }

    private var isGalleryMode: Bool {
        if case .gallery = session.mode { return true }
        return false
    }

    private var hoverScale: CGFloat {
        if reduceMotion { return 1 }
        return isHovered ? DesignTokens.galleryHoverScale : 1
    }

    /// Figma `4656:939` / `video-marker` `4668:952` — only when autoplay is off.
    private var showsPlayMarker: Bool {
        !session.autoplayEnabled
            && isHovered
            && (item.kind == .gif || item.kind == .video)
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .image:
            ThumbnailImageView(item: item)
        case .gif:
            // Thumbnail stays under GIF so enabling autoplay doesn't flash empty.
            ZStack {
                ThumbnailImageView(item: item)
                if allowedToPlay {
                    AnimatedGIFView(url: item.url, isPlaying: true, maxPixel: 640)
                }
                playMarkerOverlay
            }
        case .video:
            ZStack {
                ThumbnailImageView(item: item)
                if allowedToPlay {
                    MutedLoopingVideoView(url: item.url, isPlaying: true)
                }
                playMarkerOverlay
            }
        }
    }

    @ViewBuilder
    private var playMarkerOverlay: some View {
        if showsPlayMarker {
            playMarker
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    /// Figma `video-marker` `4668:952`: shell 40×40 (pad 2 / corner 8), icon `play` 16 in pad 10.
    private var playMarker: some View {
        Image(systemName: "play")
            .font(.system(size: DesignTokens.iconSize, weight: .medium))
            .foregroundStyle(playMarkerIconColor)
            .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
            .padding(DesignTokens.chromeInnerPadding)
            .padding(DesignTokens.chromeShellPadding)
            .background(playMarkerFill)
            .clipShape(
                RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous)
            )
    }

    /// Light: white (Figma); dark: chrome `#2b2b2b`.
    private var playMarkerFill: Color {
        switch theme {
        case .light:
            Color.white
        case .dark:
            theme.chromeFill
        }
    }

    /// Light: Figma `#141414`; dark: chrome text `#f3f3f2`.
    private var playMarkerIconColor: Color {
        switch theme {
        case .light:
            Color(red: 20 / 255, green: 20 / 255, blue: 20 / 255)
        case .dark:
            theme.text
        }
    }

    private func refreshPlayback() {
        guard case .gallery = session.mode,
              session.autoplayEnabled,
              session.isAppActive,
              isVisible,
              item.kind == .gif || item.kind == .video else {
            if allowedToPlay {
                releasePlayback()
            } else {
                allowedToPlay = false
            }
            return
        }

        allowedToPlay = GalleryPlaybackCoordinator.shared.requestPlay(
            id: item.id,
            isHovered: isHovered,
            onGranted: { allowedToPlay = true },
            onRevoked: { allowedToPlay = false }
        )
    }

    private func releasePlayback() {
        GalleryPlaybackCoordinator.shared.release(id: item.id)
        allowedToPlay = false
    }
}
