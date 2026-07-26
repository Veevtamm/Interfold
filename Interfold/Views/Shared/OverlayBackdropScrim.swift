import SwiftUI

/// Figma Overlay scrim (`4624:221`): BACKGROUND_BLUR 8 (≈ CSS `blur(4px)`) + solid tint @ 0.2.
///
/// Uses SwiftUI `Material` so the gallery behind is actually sampled. AppKit
/// `CALayer.backgroundFilters` only sees AppKit layers and fails inside SwiftUI.
struct OverlayBackdropScrim: View {
    /// Figma fill over the blur (already includes opacity).
    var tint: Color

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
            Rectangle()
                .fill(tint)
        }
        .allowsHitTesting(false)
    }
}
