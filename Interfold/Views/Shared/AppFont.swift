import AppKit
import SwiftUI

enum AppFont {
    /// Geist Mono Regular — UI text styles L / M / Credits.
    static let regularPS = "GeistMono-Regular"
    /// No extra tracking; mono advances carry spacing.
    static let letterSpacing: CGFloat = 0

    static func tracking(for size: CGFloat) -> CGFloat {
        size * letterSpacing
    }

    static func creditsTracking(for size: CGFloat) -> CGFloat {
        tracking(for: size)
    }

    static func ui(size: CGFloat) -> Font {
        if NSFont(name: regularPS, size: size) != nil {
            return .custom(regularPS, size: size)
        }
        return .system(size: size, design: .monospaced)
    }

    static func nsFont(size: CGFloat) -> NSFont {
        NSFont(name: regularPS, size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func textWidth(_ string: String, size: CGFloat) -> CGFloat {
        let font = nsFont(size: size)
        let measured = (string as NSString).size(withAttributes: [
            .font: font,
            .kern: tracking(for: size),
        ])
        return ceil(measured.width)
    }
}

extension View {
    func appFont(_ size: CGFloat) -> some View {
        font(AppFont.ui(size: size))
            .tracking(AppFont.tracking(for: size))
            .lineSpacing(size == DesignTokens.fontMSize ? DesignTokens.fontMLeading - size : 0)
    }

    func appCreditsFont(_ size: CGFloat) -> some View {
        font(AppFont.ui(size: size))
            .tracking(AppFont.creditsTracking(for: size))
            .lineSpacing(DesignTokens.fontCreditsLeading - size)
    }
}
