import AppKit
import SwiftUI

/// Figma Open Gallery Settings (Grid `84:1387` / Sorting `54:962` / Order `4688:299`).
struct GallerySettingsPanel: View {
    @ObservedObject var session: AppSession
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(alignment: .trailing, spacing: DesignTokens.gallerySettingsPanelGap) {
            gridSizeCard
            sortingCard
            orderCard
        }
        .frame(width: DesignTokens.gallerySettingsPanelWidth)
    }

    /// Figma Grid size (`84:1387`): option 36pt + gap 6 + slider 36pt, card pad 2.
    private var gridSizeCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.gallerySettingsGridCardGap) {
            HStack {
                HStack(spacing: DesignTokens.settingsOptionGap) {
                    Text("Grid size")
                        .appFont(DesignTokens.pathFontSize)
                        .foregroundStyle(theme.text)
                    ChromeCounter(value: session.layout.columns)
                }

                Spacer(minLength: 0)

                HStack(spacing: DesignTokens.settingsSegmentGap) {
                    SettingsShortcutBadge(label: "–")
                    SettingsShortcutBadge(label: "+")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignTokens.gallerySettingsGridOptionPadding)
            .frame(height: DesignTokens.gallerySettingsSortRowHeight)

            GridSizeSlider(
                value: Binding(
                    get: { session.layout.columns },
                    set: { session.setColumnCount($0) }
                ),
                trackFill: NSColor(theme.chromeQuietFill),
                progressFill: NSColor(theme.chromeSelectedFill),
                markFill: NSColor(theme.chromeMuted),
                markUsesPlusLighter: theme == .light
            )
            .frame(height: DesignTokens.gallerySettingsSliderHeight)
            .chromeCursor(.resizeLeftRight)
        }
        .padding(DesignTokens.gallerySettingsGridCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.settingsPanelCorner, style: .continuous))
        .contentShape(Rectangle())
    }

    /// Figma Sorting (`54:962`): shell pad 2, gap 6 header→options, gap 2 between rows.
    private var sortingCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.gallerySettingsSortCardGap) {
            Text("Sorting by:")
                .appFont(DesignTokens.pathFontSize)
                .foregroundStyle(theme.text)
                .padding(.horizontal, DesignTokens.chromeInnerPadding)
                .frame(maxWidth: .infinity, minHeight: DesignTokens.gallerySettingsSortRowHeight, alignment: .leading)

            VStack(alignment: .leading, spacing: DesignTokens.gallerySettingsSortGap) {
                ForEach(GallerySortMode.allCases, id: \.self) { mode in
                    SortModeRow(
                        systemName: mode.settingsIconName,
                        title: mode.settingsTitle,
                        shortcut: mode.settingsShortcut,
                        isSelected: session.sortMode == mode
                    ) {
                        session.setSortMode(mode)
                    }
                }
            }
        }
        .padding(DesignTokens.chromeShellPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.settingsPanelCorner, style: .continuous))
    }

    /// Figma Order card (`4688:299`): separate shell under Sorting; Tab toggles Asc / Desc.
    /// Leading `arrow.up.arrow.down` (􀄬) — same as Figma, not trailing Asc/Desc arrows.
    private var orderCard: some View {
        SortModeRow(
            systemName: "arrow.up.arrow.down",
            title: "Change order",
            shortcut: "Tab",
            isSelected: false
        ) {
            session.toggleSortOrder()
        }
        .padding(DesignTokens.chromeShellPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.settingsPanelCorner, style: .continuous))
    }
}

private struct SortModeRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var systemName: String? = nil
    let title: String
    let shortcut: String
    let isSelected: Bool
    let action: () -> Void

    private var fill: Color {
        theme.chromeInteractiveFill(isSelected: isSelected, isHovered: isHovered)
    }

    private var foreground: Color {
        isSelected ? theme.chromeSelectedText : theme.text
    }

    /// Figma Sorting: blend only on hover (not selected / idle).
    private var shortcutBlend: Bool {
        isHovered && !isSelected
    }

    var body: some View {
        Button(action: action) {
            HStack {
                HStack(spacing: DesignTokens.settingsOptionGap) {
                    if let systemName {
                        Image(systemName: systemName)
                            .font(.system(size: DesignTokens.settingsIconPointSize, weight: .medium))
                            .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                    }
                    Text(title)
                        .appFont(DesignTokens.pathFontSize)
                        .frame(height: DesignTokens.iconSize)
                }
                .foregroundStyle(foreground)
                Spacer(minLength: 8)
                SettingsShortcutBadge(label: shortcut, usesBlend: shortcutBlend)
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

extension GallerySortMode {
    /// Figma Sorting (`54:962`): short labels under «Sorting by:».
    var settingsTitle: String {
        switch self {
        case .folder: return "Folders"
        case .name: return "Name"
        case .date: return "Date"
        case .type: return "Type"
        case .random: return "Random"
        }
    }

    /// Figma Sorting: only Random has a leading icon (􀊝 shuffle).
    var settingsIconName: String? {
        switch self {
        case .random: return "shuffle"
        case .folder, .name, .date, .type: return nil
        }
    }

    var settingsShortcut: String {
        switch self {
        case .folder: return "1"
        case .name: return "2"
        case .date: return "3"
        case .type: return "4"
        case .random: return "R"
        }
    }
}

/// Figma Shortcut (letter / Tab / ⌘+letter, SF 11).
/// Color always `chromeMuted` (`#dadad9` light / `#444443` dark).
/// Hover: Light `.plusDarker` / Dark `.plusLighter`. Selected + idle: no blend.
struct SettingsShortcutBadge: View {
    @Environment(\.appTheme) private var theme

    enum Kind {
        case label(String)
        case command(String)
    }

    let kind: Kind
    /// When true — Plus Darker (light) / Plus Lighter (dark). Figma hover Shortcut.
    var usesBlend: Bool = false

    init(label: String, usesBlend: Bool = false) {
        kind = .label(label)
        self.usesBlend = usesBlend
    }

    /// Figma ⌘ + letter (two 16×16 cells).
    init(commandLetter: String, usesBlend: Bool = false) {
        kind = .command(commandLetter)
        self.usesBlend = usesBlend
    }

    private var blendMode: BlendMode {
        theme.chromeMutedHoverBlend(active: usesBlend)
    }

    var body: some View {
        HStack(spacing: 0) {
            switch kind {
            case .label(let text):
                Text(text)
                    .font(.system(size: DesignTokens.settingsShortcutFontSize, weight: .regular))
                    .frame(
                        width: text.count <= 1
                            ? DesignTokens.settingsShortcutSize
                            : DesignTokens.settingsShortcutWideWidth,
                        height: DesignTokens.settingsShortcutSize
                    )
            case .command(let letter):
                Image(systemName: "command")
                    .font(.system(size: DesignTokens.settingsShortcutFontSize, weight: .regular))
                    .frame(
                        width: DesignTokens.settingsShortcutSize,
                        height: DesignTokens.settingsShortcutSize
                    )
                Text(letter)
                    .font(.system(size: DesignTokens.settingsShortcutFontSize, weight: .regular))
                    .frame(
                        width: DesignTokens.settingsShortcutSize,
                        height: DesignTokens.settingsShortcutSize
                    )
            }
        }
        .foregroundStyle(theme.chromeMuted)
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.settingsShortcutCorner, style: .continuous)
                .strokeBorder(theme.chromeMuted, lineWidth: 1)
        )
        .compositingGroup()
        .blendMode(blendMode)
    }
}
