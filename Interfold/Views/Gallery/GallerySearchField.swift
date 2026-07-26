import SwiftUI

/// Figma Open search (`93:876`): 284×40 shell. No placeholder.
struct GallerySearchField: View {
    @Binding var text: String
    @Binding var isFocused: Bool

    var body: some View {
        ChromeTextInputShell(
            text: $text,
            isFocused: $isFocused,
            width: DesignTokens.searchFieldWidth
        )
    }
}
