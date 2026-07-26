import SwiftUI

/// Figma Viewer Options (`54:343` / legacy `4606:24599`) under the ellipsis chrome.
/// Gallery reuses the same rows without Original size / shortcut badges.
struct ViewerOptionsPanel: View {
    @Environment(\.appTheme) private var theme

    /// Original size is for image / GIF only — not video.
    var showsOriginalSizeOption: Bool = true
    /// Google Lens only works for stills — hide for video.
    var showsSearchInInternetOption: Bool = true
    /// Viewer shows Z / F / G / ⌘C; Gallery cell menu omits badges.
    var showsShortcuts: Bool = true
    var onOriginalSize: () -> Void = {}
    var onRevealInFinder: () -> Void
    var onSearchInInternet: () -> Void
    var onCopyMedia: () -> Void

    var body: some View {
        VStack(spacing: DesignTokens.gallerySettingsSortGap) {
            if showsOriginalSizeOption {
                ViewerOptionsRow(
                    title: "Original size",
                    shortcut: showsShortcuts ? .label("Z") : nil,
                    action: onOriginalSize
                )
            }
            ViewerOptionsRow(
                title: "Reveal in Finder",
                shortcut: showsShortcuts ? .label("F") : nil,
                action: onRevealInFinder
            )
            if showsSearchInInternetOption {
                ViewerOptionsRow(
                    title: "Google Lens",
                    shortcut: showsShortcuts ? .label("G") : nil,
                    action: onSearchInInternet
                )
            }
            ViewerOptionsRow(
                title: "Copy",
                shortcut: showsShortcuts ? .command("C") : nil,
                action: onCopyMedia
            )
        }
        .padding(DesignTokens.chromeShellPadding)
        .frame(width: DesignTokens.gallerySettingsPanelWidth, alignment: .leading)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.settingsPanelCorner, style: .continuous))
    }
}

private struct ViewerOptionsRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let shortcut: SettingsShortcutBadge.Kind?
    let action: () -> Void

    private var fill: Color {
        isHovered ? theme.chromeQuietFill : Color.clear
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .appFont(DesignTokens.pathFontSize)
                    .foregroundStyle(theme.text)
                    .frame(height: DesignTokens.iconSize)
                if let shortcut {
                    Spacer(minLength: 8)
                    SettingsShortcutBadge(kind: shortcut, usesBlend: isHovered)
                }
            }
            .padding(DesignTokens.chromeInnerPadding)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.gallerySettingsSortRowHeight, alignment: .leading)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            if hovering {
                UISoundPlayer.playHover()
            }
            if reduceMotion {
                isHovered = hovering
            } else {
                withAnimation(
                    DesignTokens.uiEaseOut(
                        duration: DesignTokens.chromeHoverDuration,
                        reduceMotion: reduceMotion
                    )
                ) {
                    isHovered = hovering
                }
            }
        }
    }
}

private extension SettingsShortcutBadge {
    init(kind: Kind, usesBlend: Bool = false) {
        self.kind = kind
        self.usesBlend = usesBlend
    }
}
