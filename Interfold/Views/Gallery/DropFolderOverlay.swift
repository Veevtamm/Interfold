import SwiftUI

/// Figma Overlay (`4624:183`): full-window drop target — blur scrim + centered title.
struct DropFolderOverlay: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack {
            OverlayBackdropScrim(tint: theme.dropOverlayTint)
                .ignoresSafeArea()

            Text("Drop folder to Open")
                .appFont(DesignTokens.firstOpenTitleSize)
                .lineSpacing(DesignTokens.firstOpenTitleLeading - DesignTokens.firstOpenTitleSize)
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
