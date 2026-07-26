import Foundation
import SwiftUI

/// Live effect preview drafts + export gate (Viewer Effects chrome).
@MainActor
final class EffectsWorkspace: ObservableObject {
    @Published var isImageDitheringPreviewActive = false
    @Published var isHalftoneDotsPreviewActive = false
    @Published var imageDithering = ImageDitheringSettings.default
    @Published var halftoneDots = HalftoneDotsSettings.default
    /// Save / Replace in flight — disables action buttons.
    @Published var isEffectExportInFlight = false

    var isEffectPreviewActive: Bool {
        isImageDitheringPreviewActive || isHalftoneDotsPreviewActive
    }

    /// Preview swap must not inherit panel fade (blank flash over media).
    func activateDitheringPreview() {
        DesignTokens.withoutAnimation {
            isHalftoneDotsPreviewActive = false
            isImageDitheringPreviewActive = true
        }
    }

    func activateHalftonePreview() {
        DesignTokens.withoutAnimation {
            isImageDitheringPreviewActive = false
            isHalftoneDotsPreviewActive = true
        }
    }

    func clearPreviews() {
        DesignTokens.withoutAnimation {
            isImageDitheringPreviewActive = false
            imageDithering = .default
            isHalftoneDotsPreviewActive = false
            halftoneDots = .default
        }
    }
}
