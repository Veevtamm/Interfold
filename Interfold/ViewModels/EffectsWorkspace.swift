import Foundation
import SwiftUI

/// Which live preview is on. Settings stay beside it so sliders can bind without swapping the case.
enum LiveEffect: Equatable {
    case dithering
    case halftone
}

/// Live effect preview drafts + export gate (Viewer Effects chrome).
@MainActor
final class EffectsWorkspace: ObservableObject {
    @Published var active: LiveEffect?
    @Published var imageDithering = ImageDitheringSettings.default
    @Published var halftoneDots = HalftoneDotsSettings.default
    /// Save / Replace in flight — disables action buttons.
    @Published var isEffectExportInFlight = false

    var isEffectPreviewActive: Bool { active != nil }

    var livePreview: EffectLivePreview? {
        switch active {
        case .dithering: return .dithering(imageDithering)
        case .halftone: return .halftone(halftoneDots)
        case nil: return nil
        }
    }

    /// Preview swap must not inherit panel fade (blank flash over media).
    func activateDitheringPreview() {
        DesignTokens.withoutAnimation { active = .dithering }
    }

    func activateHalftonePreview() {
        DesignTokens.withoutAnimation { active = .halftone }
    }

    func clearPreviews() {
        DesignTokens.withoutAnimation {
            active = nil
            imageDithering = .default
            halftoneDots = .default
        }
    }
}
