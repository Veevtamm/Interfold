import SwiftUI

extension AnyTransition {
    /// Origin-aware panel: scale + opacity from trigger; exit is opacity-only (faster).
    static func chromePanel(anchor: UnitPoint) -> AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(
                with: .scale(scale: DesignTokens.panelEnterScale, anchor: anchor)
            ),
            removal: .opacity
        )
    }

    /// Search / link field growing from the chrome button edge.
    static func chromeField(anchor: UnitPoint) -> AnyTransition {
        .opacity.combined(
            with: .scale(scale: DesignTokens.panelEnterScale, anchor: anchor)
        )
    }
}
