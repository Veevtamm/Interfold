import SwiftUI

/// App appearance. UI sets via `AppSession.setTheme`; colors flow through `EnvironmentValues.appTheme`.
/// Figma Light `4655:670` / Dark `4654:245`.
enum AppTheme: String, CaseIterable, Sendable, Equatable {
    case light
    case dark

    var background: Color {
        switch self {
        case .light:
            Color(red: 231 / 255, green: 231 / 255, blue: 230 / 255) // #e7e7e6
        case .dark:
            Color(red: 56 / 255, green: 56 / 255, blue: 55 / 255) // #383837
        }
    }

    /// Primary label / icon on chrome shells and page chrome text.
    var text: Color {
        switch self {
        case .light:
            Color(red: 43 / 255, green: 43 / 255, blue: 43 / 255) // #2b2b2b
        case .dark:
            Color(red: 243 / 255, green: 243 / 255, blue: 242 / 255) // #f3f3f2
        }
    }

    /// Chip / panel shell fill.
    var chromeFill: Color {
        switch self {
        case .light:
            Color(red: 243 / 255, green: 243 / 255, blue: 242 / 255) // #f3f3f2
        case .dark:
            Color(red: 43 / 255, green: 43 / 255, blue: 43 / 255) // #2b2b2b
        }
    }

    /// Unselected segment / hover chip fill (`#e2e2e1` light / `#3e3e3e` dark).
    var chromeQuietFill: Color {
        switch self {
        case .light:
            Color(red: 226 / 255, green: 226 / 255, blue: 225 / 255) // #e2e2e1
        case .dark:
            Color(red: 62 / 255, green: 62 / 255, blue: 62 / 255) // #3e3e3e
        }
    }

    /// Hover on selected chrome — opposite theme’s quiet fill (dark chip → `#3e3e3e`, light chip → `#e2e2e1`).
    var chromeSelectedHoverFill: Color {
        switch self {
        case .light: AppTheme.dark.chromeQuietFill
        case .dark: AppTheme.light.chromeQuietFill
        }
    }

    /// Selected segment / selected chrome inner.
    var chromeSelectedFill: Color {
        switch self {
        case .light:
            Color(red: 43 / 255, green: 43 / 255, blue: 43 / 255) // #2b2b2b
        case .dark:
            Color(red: 243 / 255, green: 243 / 255, blue: 242 / 255) // #f3f3f2
        }
    }

    var chromeSelectedText: Color {
        switch self {
        case .light:
            Color(red: 243 / 255, green: 243 / 255, blue: 242 / 255) // #f3f3f2
        case .dark:
            Color(red: 43 / 255, green: 43 / 255, blue: 43 / 255) // #2b2b2b
        }
    }

    /// Row / chip fill for idle · hover · selected · selected+hover.
    func chromeInteractiveFill(isSelected: Bool, isHovered: Bool) -> Color {
        if isSelected {
            return isHovered ? chromeSelectedHoverFill : chromeSelectedFill
        }
        return isHovered ? chromeQuietFill : Color.clear
    }

    /// Muted chrome text / counter / shortcut border (`#dadad9` light / `#444443` dark).
    var chromeMuted: Color {
        switch self {
        case .light:
            Color(red: 218 / 255, green: 218 / 255, blue: 217 / 255) // #dadad9
        case .dark:
            Color(red: 68 / 255, green: 68 / 255, blue: 67 / 255) // #444443
        }
    }

    /// Shortcut / Path counter hover: Light Plus Darker / Dark Plus Lighter. Idle / selected: `.normal`.
    func chromeMutedHoverBlend(active: Bool) -> BlendMode {
        guard active else { return .normal }
        switch self {
        case .light: return .plusDarker
        case .dark: return .plusLighter
        }
    }

    /// Grid slider track / ticks (`#444443` light / `#dadad9` dark).
    var chromeTrack: Color {
        switch self {
        case .light:
            Color(red: 68 / 255, green: 68 / 255, blue: 67 / 255) // #444443
        case .dark:
            Color(red: 218 / 255, green: 218 / 255, blue: 217 / 255) // #dadad9
        }
    }

    /// Subtle fill while a gallery thumbnail loads.
    var thumbnailPlaceholder: Color {
        switch self {
        case .light:
            Color.black.opacity(0.06)
        case .dark:
            Color.white.opacity(0.06)
        }
    }

    /// Drop / first-open overlay scrim tint (page background @ 0.2).
    var dropOverlayTint: Color {
        background.opacity(0.2)
    }

    var colorScheme: ColorScheme {
        switch self {
        case .light: .light
        case .dark: .dark
        }
    }
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .light
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}
