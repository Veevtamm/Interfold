import Foundation

/// Sub-destination inside Viewer Effects chrome (list ↔ settings).
enum EffectsDestination: Equatable, Sendable {
    case list
    case dithering
    case halftone
}

/// Mutually exclusive chrome panels (gallery / viewer). At most one is open.
enum ChromePanel: Equatable, Sendable {
    case appSettings
    case gallerySettings
    case search
    case importLink
    case pathMenu
    case viewerOptions
    /// Viewer Effects chrome: list (`84:702`) or a settings destination.
    case effects(EffectsDestination)

    var isEffects: Bool {
        if case .effects = self { return true }
        return false
    }

    var effectsDestination: EffectsDestination? {
        if case .effects(let destination) = self { return destination }
        return nil
    }
}
