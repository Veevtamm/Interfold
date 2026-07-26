import AppKit
import SwiftUI

// MARK: - Toggle row

/// Toggle / action row — selected + hover like App Settings (`chromeInteractiveFill`).
struct EffectChromeRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    var isSelected: Bool = false
    let action: () -> Void

    private var fill: Color {
        theme.chromeInteractiveFill(isSelected: isSelected, isHovered: isHovered)
    }

    private var foreground: Color {
        isSelected ? theme.chromeSelectedText : theme.text
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .appFont(DesignTokens.pathFontSize)
                .foregroundStyle(foreground)
                .frame(height: DesignTokens.iconSize)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DesignTokens.chromeInnerPadding)
                .frame(maxWidth: .infinity, minHeight: DesignTokens.gallerySettingsSortRowHeight, alignment: .leading)
                .background(fill)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            if hovering { UISoundPlayer.playHover() }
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

// MARK: - Expandable enum menu (Type / Grid)

/// Figma Type (`85:957`): idle «Title: Value» + chevron · hover quiet · open expands in place.
struct EffectLabeledMenuRow<Option: EffectMenuOption>: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var hoveredOption: Option?

    let propertyTitle: String
    let options: [Option]
    @Binding var selection: Option
    @Binding var isMenuOpen: Bool
    var onOpen: () -> Void = {}

    var body: some View {
        Group {
            if isMenuOpen {
                openMenu
            } else {
                closedRow
            }
        }
        .animation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.chromeHoverDuration,
                reduceMotion: reduceMotion
            ),
            value: isMenuOpen
        )
    }

    private var closedRow: some View {
        Button {
            openMenuAnimated()
        } label: {
            HStack {
                Text("\(propertyTitle): \(selection.label)")
                    .appFont(DesignTokens.pathFontSize)
                    .foregroundStyle(theme.text)
                    .frame(height: DesignTokens.iconSize)
                Spacer(minLength: 8)
                Image(systemName: "chevron.compact.up.chevron.compact.down")
                    .font(.system(size: DesignTokens.iconSize, weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
            }
            .padding(DesignTokens.chromeInnerPadding)
            .frame(
                maxWidth: .infinity,
                minHeight: DesignTokens.gallerySettingsSortRowHeight,
                alignment: .leading
            )
            .background(isHovered ? theme.chromeQuietFill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            if hovering { UISoundPlayer.playHover() }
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

    private var openMenu: some View {
        VStack(alignment: .leading, spacing: DesignTokens.effectsTypeOpenGap) {
            Button {
                closeMenuAnimated()
            } label: {
                HStack {
                    Text(propertyTitle)
                        .appFont(DesignTokens.pathFontSize)
                        .foregroundStyle(theme.text)
                        .frame(height: DesignTokens.iconSize)
                    Spacer(minLength: 8)
                    Image(systemName: "xmark")
                        .font(.system(size: DesignTokens.iconSize, weight: .medium))
                        .foregroundStyle(theme.text)
                        .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                }
                .padding(DesignTokens.chromeInnerPadding)
                .frame(
                    maxWidth: .infinity,
                    minHeight: DesignTokens.gallerySettingsSortRowHeight,
                    alignment: .leading
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(ChromePressButtonStyle())
            .chromeCursor(.pointingHand)

            VStack(spacing: DesignTokens.gallerySettingsSortGap) {
                ForEach(options) { option in
                    optionRow(option)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Figma open Type (`85:1018`): whole dropdown sits on hover/quiet fill.
        .background(theme.chromeQuietFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
    }

    private func optionRow(_ option: Option) -> some View {
        let isSelected = selection == option
        let isOptionHovered = hoveredOption == option
        // Figma `85:957` open: wrapper = quiet `#e2e2e1`; option hover darkens it to `#c5c5c3`
        // (`85:1073`). Idle = clear; selected = dark (`85:1061`).
        let fill: Color = {
            if isSelected { return theme.chromeSelectedFill }
            if isOptionHovered {
                return theme == .light
                    ? Color.black.opacity(0.13)
                    : Color.white.opacity(0.13)
            }
            return Color.clear
        }()
        let foreground = isSelected ? theme.chromeSelectedText : theme.text

        return Button {
            selection = option
            closeMenuAnimated()
        } label: {
            Text(option.label)
                .appFont(DesignTokens.pathFontSize)
                .foregroundStyle(foreground)
                .frame(height: DesignTokens.iconSize)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DesignTokens.chromeInnerPadding)
                .frame(
                    maxWidth: .infinity,
                    minHeight: DesignTokens.gallerySettingsSortRowHeight,
                    alignment: .leading
                )
                .background(fill)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            withAnimation(
                DesignTokens.uiEaseOut(
                    duration: DesignTokens.chromeHoverDuration,
                    reduceMotion: reduceMotion
                )
            ) {
                if hovering {
                    if hoveredOption != option { UISoundPlayer.playHover() }
                    hoveredOption = option
                } else if hoveredOption == option {
                    hoveredOption = nil
                }
            }
        }
    }

    private func openMenuAnimated() {
        onOpen()
        withAnimation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.chromeHoverDuration,
                reduceMotion: reduceMotion
            )
        ) {
            isMenuOpen = true
            isHovered = false
        }
    }

    private func closeMenuAnimated() {
        withAnimation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.chromeHoverDuration,
                reduceMotion: reduceMotion
            )
        ) {
            isMenuOpen = false
            hoveredOption = nil
        }
    }
}

// MARK: - Actions

struct EffectActionButton: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let systemName: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.settingsOptionGap) {
                Image(systemName: systemName)
                    .font(.system(size: DesignTokens.iconSize, weight: .medium))
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                Text(title)
                    .appFont(DesignTokens.pathFontSize)
                    .frame(height: DesignTokens.iconSize)
            }
            .foregroundStyle(theme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.chromeInnerPadding)
            .background(isHovered ? theme.chromeQuietFill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            if hovering { UISoundPlayer.playHover() }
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
