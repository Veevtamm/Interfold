import SwiftUI

/// Effects chrome: list morphs into selected chip, then settings scale in from top.
struct EffectsChromePanel: View {
    @ObservedObject var session: AppSession
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var onSaveAsNew: () -> Void
    var onReplace: () -> Void

    @State private var showsSettings = false
    @State private var choreographyTask: Task<Void, Never>?
    /// One-shot: list row click wants list→chip→settings; keyboard leaves this false.
    @State private var pendingChoreographedOpen = false
    /// Last effects mode, so the macOS 13 `onChange` can see the previous value.
    @State private var trackedMode: EffectsDestination = .list

    private var mode: EffectsDestination {
        switch session.openPanel?.effectsDestination {
        case .dithering: return .dithering
        case .halftone: return .halftone
        case .list, .none: return .list
        }
    }

    private var morphAnimation: Animation? {
        DesignTokens.uiEaseInOut(
            duration: DesignTokens.effectsMorphDuration,
            reduceMotion: reduceMotion
        )
    }

    private var settingsRevealAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.effectsSettingsRevealDuration,
            reduceMotion: reduceMotion
        )
    }

    private var settingsExitAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.panelFadeDuration,
            reduceMotion: reduceMotion
        )
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: DesignTokens.effectsStackGap) {
            selectionShell

            if showsSettings, mode == .dithering {
                ImageDitheringSettingsPanel(
                    session: session,
                    onSaveAsNew: onSaveAsNew,
                    onReplace: onReplace
                )
                // Origin-aware scale-in from chip (Emil: never bare opacity / scale(0)).
                .transition(.chromePanel(anchor: .top))
            }

            if showsSettings, mode == .halftone {
                HalftoneDotsSettingsPanel(
                    session: session,
                    onSaveAsNew: onSaveAsNew,
                    onReplace: onReplace
                )
                .transition(.chromePanel(anchor: .top))
            }
        }
        .onAppear {
            trackedMode = mode
            // ⌘D / ⌘H (or reopen) — settings already the destination.
            if mode != .list {
                showsSettings = true
            }
        }
        .onChange(of: mode) { newMode in
            let oldMode = trackedMode
            trackedMode = newMode
            handleModeChange(from: oldMode, to: newMode)
        }
        .onDisappear {
            choreographyTask?.cancel()
            choreographyTask = nil
        }
    }

    private func handleModeChange(from oldMode: EffectsDestination, to newMode: EffectsDestination) {
        choreographyTask?.cancel()
        choreographyTask = nil

        if newMode == .list {
            pendingChoreographedOpen = false
            showsSettings = false
            return
        }

        let shouldChoreograph = pendingChoreographedOpen
            && oldMode == .list
            && !reduceMotion
        pendingChoreographedOpen = false

        // Keyboard / reduced motion / direct open: show settings immediately.
        guard shouldChoreograph else {
            showsSettings = true
            return
        }

        // List → effect: morph chip first, then reveal settings.
        showsSettings = false
        let delay = DesignTokens.effectsMorphDuration
        choreographyTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            guard session.isEffectsChromeOpen, mode == newMode else { return }
            withAnimation(settingsRevealAnimation) {
                showsSettings = true
            }
        }
    }

    private func openEffectFromList(_ open: () -> Void) {
        pendingChoreographedOpen = true
        animateMorph(open)
    }

    private func animateMorph(_ updates: () -> Void) {
        if let morphAnimation {
            withAnimation(morphAnimation, updates)
        } else {
            updates()
        }
    }

    /// ✕: hide settings, then morph chip → list.
    private func dismissToList() {
        choreographyTask?.cancel()
        choreographyTask = nil

        guard showsSettings, !reduceMotion else {
            animateMorph { session.backToEffectsList() }
            return
        }

        withAnimation(settingsExitAnimation) {
            showsSettings = false
        }
        let delay = DesignTokens.panelFadeDuration
        choreographyTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            // Effects ✕ may have closed chrome during the settings exit.
            guard session.isEffectsChromeOpen else { return }
            animateMorph {
                session.backToEffectsList()
            }
        }
    }

    /// Shared chrome shell — list ↔ selected chip (height morphs in place).
    private var selectionShell: some View {
        VStack(alignment: .leading, spacing: mode == .list ? DesignTokens.importContentGap : 0) {
            if mode == .list {
                Text("Effects list")
                    .appFont(DesignTokens.pathFontSize)
                    .foregroundStyle(theme.text)
                    .padding(DesignTokens.chromeInnerPadding)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: DesignTokens.gallerySettingsSortRowHeight,
                        alignment: .leading
                    )
                    .transition(.opacity)

                VStack(spacing: DesignTokens.gallerySettingsSortGap) {
                    EffectsListRow(
                        title: "Image Dithering",
                        commandLetter: "D"
                    ) {
                        openEffectFromList { session.openImageDithering() }
                    }

                    EffectsListRow(
                        title: "Halftone Dots",
                        commandLetter: "H"
                    ) {
                        openEffectFromList { session.openHalftoneDots() }
                    }
                }
                .transition(.opacity)
            } else {
                EffectsSelectedChipButton(
                    title: mode == .dithering ? "Image Dithering" : "Halftone Dots"
                ) {
                    dismissToList()
                }
                .transition(.opacity)
            }
        }
        .padding(DesignTokens.chromeShellPadding)
        .frame(width: DesignTokens.effectsPanelWidth, alignment: .leading)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.settingsPanelCorner, style: .continuous))
    }
}

/// Selected effect row inside the morphing shell (Figma `93:895`).
private struct EffectsSelectedChipButton: View {
    @Environment(\.appTheme) private var theme

    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .appFont(DesignTokens.pathFontSize)
                    .frame(height: DesignTokens.iconSize)
                Spacer(minLength: 8)
                Image(systemName: "xmark")
                    .font(.system(size: DesignTokens.iconSize, weight: .medium))
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
            }
            .foregroundStyle(theme.chromeSelectedText)
            .padding(DesignTokens.chromeInnerPadding)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.gallerySettingsSortRowHeight, alignment: .leading)
            .background(theme.chromeSelectedFill)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
    }
}

private struct EffectsListRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let commandLetter: String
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
                Spacer(minLength: 8)
                SettingsShortcutBadge(commandLetter: commandLetter, usesBlend: isHovered)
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
