import SwiftUI

/// Figma Gallery — First open (`4573:5290`): dimmed overlay + centered drop prompt.
/// Path «Select folder» lives in gallery chrome (`PathFoldersPanel`).
struct FirstOpenOverlay: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            OverlayBackdropScrim(tint: theme.dropOverlayTint)
                .ignoresSafeArea()

            Text("Drop folder to Open")
                .appFont(DesignTokens.firstOpenTitleSize)
                .lineSpacing(DesignTokens.firstOpenTitleLeading - DesignTokens.firstOpenTitleSize)
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .scaleEffect(appeared ? 1 : DesignTokens.firstOpenEnterScale)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(appeared ? 1 : 0)
        .allowsHitTesting(false)
        .onAppear {
            guard !appeared else { return }
            withAnimation(
                DesignTokens.uiEaseOut(
                    duration: DesignTokens.firstOpenEnterDuration,
                    reduceMotion: reduceMotion
                )
            ) {
                appeared = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Drop a folder to open, or select a folder")
    }
}
