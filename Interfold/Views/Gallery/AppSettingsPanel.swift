import AppKit
import SwiftUI

/// Figma Open App Settings panel (`4606:5368` / Settings `4626:482` / themes `4655:670`+`4654:245`).
/// On / selected rows: selected fill + selected text; hover idle: quiet; hover selected: opposite-theme quiet.
struct AppSettingsPanel: View {
    @ObservedObject var session: AppSession
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(spacing: DesignTokens.gallerySettingsSortGap) {
            // Figma App Settings order: Theme → Hide interface → Sounds → Autoplay → footer
            SettingsToggleRow(
                systemName: "circle.lefthalf.filled",
                title: "Theme: \(session.theme == .dark ? "Dark" : "Light")",
                shortcut: "T",
                isOn: false
            ) {
                session.toggleTheme()
            }

            SettingsToggleRow(
                systemName: "inset.filled.topthird.square",
                title: "Hide interface",
                shortcut: "H",
                isOn: false
            ) {
                session.toggleChromeVisible()
            }

            SettingsToggleRow(
                systemName: "speaker.wave.1",
                title: "Sounds",
                shortcut: "S",
                isOn: session.soundsEnabled
            ) {
                session.toggleSounds()
            }

            SettingsToggleRow(
                systemName: "play",
                title: "Autoplay",
                shortcut: "A",
                isOn: session.autoplayEnabled
            ) {
                session.toggleAutoplay()
            }

            footer
        }
        .padding(DesignTokens.chromeShellPadding)
        .frame(width: DesignTokens.settingsPanelWidth, alignment: .leading)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.settingsPanelCorner, style: .continuous))
    }

    private var footer: some View {
        HStack(alignment: .top) {
            HStack(spacing: 0) {
                Text("Interfold")
                    .foregroundStyle(theme.text)
                Text(" by ")
                    .foregroundStyle(theme.chromeMuted)
                SettingsCreditLink()
            }
            .appCreditsFont(DesignTokens.settingsOptionFontSize)
            .frame(height: DesignTokens.iconSize, alignment: .center)

            Spacer(minLength: 8)

            SettingsVersionLabel(label: Self.versionLabel)
        }
        .padding(DesignTokens.chromeInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Figma footer style `v.0.3` from `CFBundleShortVersionString` (drops trailing `.0` patch).
    private static var versionLabel: String {
        let marketing = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "0.0"
        let short = marketing.replacingOccurrences(of: #"\.0$"#, with: "", options: .regularExpression)
        return "v.\(short)"
    }
}

/// Footer version — always text color; hover reveals 12pt reload; status on the line below.
private struct SettingsVersionLabel: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let label: String
    @State private var isHovered = false
    @State private var isChecking = false
    @State private var statusText: String?

    private var showsReloadIcon: Bool {
        isHovered || isChecking
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Button {
                checkForUpdate()
            } label: {
                HStack(spacing: 4) {
                    Text(label)
                        .appCreditsFont(DesignTokens.settingsOptionFontSize)
                        .foregroundStyle(theme.text)

                    if showsReloadIcon {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: DesignTokens.settingsIconPointSize, weight: .medium))
                            .foregroundStyle(theme.text)
                            .frame(
                                width: DesignTokens.settingsIconPointSize,
                                height: DesignTokens.settingsIconPointSize
                            )
                            .transition(.opacity)
                    }
                }
                .frame(height: DesignTokens.iconSize, alignment: .center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .chromeCursor(.pointingHand, enabled: !isChecking)
            .disabled(isChecking)

            if let statusText {
                Text(statusText)
                    .appCreditsFont(DesignTokens.settingsOptionFontSize)
                    .foregroundStyle(theme.text)
                    .transition(.opacity)
            }
        }
        .animation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.chromeHoverDuration,
                reduceMotion: reduceMotion
            ),
            value: showsReloadIcon
        )
        .animation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.chromeHoverDuration,
                reduceMotion: reduceMotion
            ),
            value: statusText
        )
        .onHover { hovering in
            if hovering, !isChecking {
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

    private func checkForUpdate() {
        guard !isChecking else { return }
        isChecking = true
        UISoundPlayer.playPress()
        statusText = "Checking…"

        Task {
            let result = await AppUpdateChecker.check()
            await MainActor.run {
                switch result {
                case .updateAvailable(_, _, let releaseURL):
                    statusText = nil
                    isChecking = false
                    NSWorkspace.shared.open(releaseURL)
                case .upToDate:
                    showStatus("Up to date")
                case .failed:
                    showStatus("Can't check")
                }
            }
        }
    }

    private func showStatus(_ text: String) {
        statusText = text
        isChecking = false
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            await MainActor.run {
                withAnimation(
                    DesignTokens.uiEaseOut(
                        duration: DesignTokens.chromeHoverDuration,
                        reduceMotion: reduceMotion
                    )
                ) {
                    statusText = nil
                }
            }
        }
    }
}

/// Footer credit — `#DADAD9` / `chromeMuted` idle; hover → `theme.text` like Interfold.
private struct SettingsCreditLink: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private static let instagramURL = URL(string: "https://www.instagram.com/veevtamm/")!

    var body: some View {
        Text("Misha M.")
            .foregroundStyle(isHovered ? theme.text : theme.chromeMuted)
            .contentShape(Rectangle())
            .onTapGesture {
                NSWorkspace.shared.open(Self.instagramURL)
            }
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

private struct SettingsToggleRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let systemName: String
    let title: String
    let shortcut: String
    let isOn: Bool
    let action: () -> Void

    private var fill: Color {
        theme.chromeInteractiveFill(isSelected: isOn, isHovered: isHovered)
    }

    private var foreground: Color {
        isOn ? theme.chromeSelectedText : theme.text
    }

    var body: some View {
        Button(action: action) {
            HStack {
                HStack(spacing: DesignTokens.settingsOptionGap) {
                    Image(systemName: systemName)
                        .font(.system(size: DesignTokens.settingsIconPointSize, weight: .medium))
                        .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                    Text(title)
                        .appFont(DesignTokens.pathFontSize)
                        .frame(height: DesignTokens.iconSize)
                }
                .foregroundStyle(foreground)

                Spacer(minLength: 8)

                SettingsShortcutBadge(
                    label: shortcut,
                    usesBlend: isHovered && !isOn
                )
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
