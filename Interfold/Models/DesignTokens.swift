import AppKit
import SwiftUI

enum DesignTokens {
    /// Colors live on `AppTheme` (via `EnvironmentValues.appTheme` / `session.theme`).
    static let chromeCorner: CGFloat = 4
    static let chromePadding: CGFloat = 6
    static let chromeTopInset: CGFloat = 12
    static let chromeCornerInset: CGFloat = 12
    // MARK: Typography (Geist Mono) — size / line-height

    /// L — overlays / titles.
    static let fontLSize: CGFloat = 22
    static let fontLLeading: CGFloat = 26
    /// M — chrome, panels, search.
    static let fontMSize: CGFloat = 14
    static let fontMLeading: CGFloat = 16
    /// Credits — settings footer.
    static let fontCreditsSize: CGFloat = 10
    static let fontCreditsLeading: CGFloat = 16

    /// Chrome / panels body (= M).
    static let pathFontSize: CGFloat = fontMSize
    static let iconSize: CGFloat = 16
    static let chromeGap: CGFloat = 6

    // MARK: Motion (emil-design-eng budgets)

    /// Strong ease-out — cubic-bezier(0.23, 1, 0.32, 1).
    static func easeOut(duration: Double) -> Animation {
        .timingCurve(0.23, 1, 0.32, 1, duration: duration)
    }

    /// Strong ease-in-out — cubic-bezier(0.77, 0, 0.175, 1). On-screen morph only.
    static func easeInOut(duration: Double) -> Animation {
        .timingCurve(0.77, 0, 0.175, 1, duration: duration)
    }

    static func uiEaseOut(duration: Double, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : easeOut(duration: duration)
    }

    static func uiEaseInOut(duration: Double, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : easeInOut(duration: duration)
    }

    /// System Reduce Motion (ViewModels without Environment).
    static var prefersReducedMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Keyboard / Escape: never animate (Raycast rule).
    static func withoutAnimation(_ updates: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, updates)
    }

    /// Gallery cell hover — subtle; tens+/day.
    static let galleryHoverScale: CGFloat = 1.03
    static let galleryHoverDuration: Double = 0.12
    /// Chrome press: scale down (not grow).
    static let chromePressScale: CGFloat = 0.97
    static let chromePressDuration: Double = 0.12
    /// Hover fill / chip quiet background.
    static let chromeHoverDuration: Double = 0.12
    /// Selected chrome icon crossfade (gear → xmark).
    static let chromeIconSwapDuration: Double = 0.16
    /// Panels / search / link field enter.
    static let panelFadeDuration: Double = 0.15
    static let panelEnterScale: CGFloat = 0.96
    /// First-open overlay enter (rare / delight).
    static let firstOpenEnterDuration: Double = 0.22
    static let firstOpenEnterScale: CGFloat = 0.97
    /// Path chip → opened folders shell morph.
    static let pathMorphDuration: Double = 0.18
    /// Effects list ↔ selected chip + Shader settings (taller than Path).
    static let effectsMorphDuration: Double = 0.22
    /// Shader settings enter after morph (dropdown-ish: 150–250ms, ease-out).
    static let effectsSettingsRevealDuration: Double = 0.18
    /// Import success chip exit before dismiss.
    static let importExitDuration: Double = 0.15

    /// Figma: media / gallery content inset from window top (and viewer bottom)
    static let contentTopInset: CGFloat = 52
    static let viewerBottomInset: CGFloat = 52
    /// Viewer media-container (Figma `4606:6455`): top/bottom 64, horizontal 12.
    static let viewerMediaTopInset: CGFloat = 64
    static let viewerMediaBottomInset: CGFloat = 64
    static let viewerMediaHorizontalInset: CGFloat = 12
    /// Filename label baseline in Viewer chrome (Figma top 24 → optical center with 40pt chips).
    static let viewerFilenameTopInset: CGFloat = 24
    /// Extra breathing room for the gallery grid (first/last row).
    static let galleryContentTopInset: CGFloat = contentTopInset + 12
    static let galleryContentBottomInset: CGFloat = galleryContentTopInset

    // MARK: First-open / new chrome chip (Figma 4573:5290, Path 4589:5409)

    /// Traffic lights origin from window top-left (Figma Window Controls: x 12, y 24).
    static let trafficLightsLeading: CGFloat = 12
    static let trafficLightsTop: CGFloat = 24
    /// Outer chip shell: white fill, 2pt inset, 8pt radius.
    static let chromeShellPadding: CGFloat = 2
    static let chromeShellCorner: CGFloat = 8
    /// Inner Hover: 10pt pad, 6pt radius, gap 12 (Select folder).
    static let chromeInnerPadding: CGFloat = 10
    static let chromeInnerCorner: CGFloat = 6
    static let chromeInnerGap: CGFloat = 12
    /// Path chip (Gallery 4589:5132): gap between folder / name / counter.
    static let pathChipGap: CGFloat = 8
    /// Path / import count (= Counter 12/12).
    static let pathCounterFontSize: CGFloat = 12
    static let pathCounterLeading: CGFloat = 12
    /// Figma Counter (`50:474`): 12pt type in 16pt row — text at y=3 (pt 3 / pb 1).
    static let pathCounterOpticalTop: CGFloat = 3
    static let pathCounterOpticalBottom: CGFloat = 1
    /// Max outer Path shell width (collapsed chip / opened menu). Long names truncate.
    static let pathMaxWidth: CGFloat = 324
    /// Top-left Path after traffic lights (Figma x=86). Fullscreen → `chromeCornerInset` (12).
    static let pathLeading: CGFloat = 86

    static func pathLeading(isFullScreen: Bool) -> CGFloat {
        isFullScreen ? chromeCornerInset : pathLeading
    }

    /// Inner content max inside Path shell (`pathMaxWidth` minus shell pad).
    static var pathMaxInnerWidth: CGFloat {
        pathMaxWidth - chromeShellPadding * 2
    }
    /// Opened Folders menu (Figma `4606:6231`): shell hugs longest name+counter; 10pt before ✕.
    static let pathMenuLabelToCloseGap: CGFloat = 10
    static let pathMenuRowGap: CGFloat = 2
    /// Grace when leaving Path chip ↔ menu so the list doesn't flicker shut.
    /// Covers morph settle; AppKit tracking re-enters under a still cursor.
    static let pathMenuHoverCloseDelayNanoseconds: UInt64 = 200_000_000
    /// Gap between top-right chrome chips (Figma 12).
    static let chromeChipGap: CGFloat = 12
    static let firstOpenTitleSize: CGFloat = fontLSize
    static let firstOpenTitleLeading: CGFloat = fontLLeading
    /// Figma Overlay (`4624:221` / First open `4667:949`): BACKGROUND_BLUR 8 (CSS ≈ half → 4px).
    static let overlayBackdropBlurRadius: CGFloat = 8
    /// Drop / first-open scrim tint lives on `AppTheme.dropOverlayTint` (page background @ 0.2).

    // MARK: App settings panel (Figma 4606:5368 / Settings 4626:482)

    static let settingsPanelWidth: CGFloat = 224
    /// Grid size card inner pad (Gallery settings); app settings shell uses `chromeShellPadding`.
    static let settingsPanelPadding: CGFloat = 12
    static let settingsPanelCorner: CGFloat = 8
    static let settingsSegmentGap: CGFloat = 4
    static let settingsSegmentCorner: CGFloat = 4
    /// Figma `Property`: gap 10 between icon / label / counter.
    static let settingsOptionGap: CGFloat = 10
    /// Footer «Interfold by…» / version (= Credits).
    static let settingsOptionFontSize: CGFloat = fontCreditsSize
    /// Figma Shortcut: 16×16 (letter) / 24×16 (Tab), SF 11, corner 2.
    static let settingsShortcutSize: CGFloat = 16
    static let settingsShortcutWideWidth: CGFloat = 24
    static let settingsShortcutFontSize: CGFloat = 11
    static let settingsShortcutCorner: CGFloat = 2
    /// Gap above settings gear: 6 + 40 button + 12 inset.
    static let settingsPanelBottomInset: CGFloat = 58
    static let settingsIconPointSize: CGFloat = 12

    // MARK: Gallery settings (Figma Sorting `54:962` / Order `4688:299`)

    static let gallerySettingsPanelWidth: CGFloat = 196
    static let gallerySettingsPanelGap: CGFloat = 6
    /// Below top chrome: 12 + 40 + 6.
    static let gallerySettingsTopInset: CGFloat = 58
    static let gallerySettingsSortRowHeight: CGFloat = 36
    /// Gap between header and options group (Figma Sorting `54:962`: 6).
    static let gallerySettingsSortCardGap: CGFloat = 6
    /// Gap between sort option rows (Figma Sorting `54:962`: 2).
    static let gallerySettingsSortGap: CGFloat = 2
    /// Cell options menu: slightly left and below cursor (window points).
    static let galleryOptionsCursorOffset: CGFloat = 4
    /// Close gallery cell options when pointer leaves menu + padding (leading/trailing).
    static let galleryOptionsHoverSlopX: CGFloat = 10
    /// Close gallery cell options when pointer leaves menu + padding (top/bottom).
    static let galleryOptionsHoverSlopY: CGFloat = 20
    /// Figma Grid size slider `84:1387` / track `84:1722`.
    static let gallerySettingsGridCardPadding: CGFloat = 2
    static let gallerySettingsGridCardGap: CGFloat = 6
    static let gallerySettingsGridOptionPadding: CGFloat = 10
    static let gallerySettingsSliderHeight: CGFloat = 36
    static let gallerySettingsSliderPaddingX: CGFloat = 4
    static let gallerySettingsSliderPaddingY: CGFloat = 6
    static let gallerySettingsSliderTickWidth: CGFloat = 2
    static let gallerySettingsSliderTickHeight: CGFloat = 8
    static let gallerySettingsSliderTickCorner: CGFloat = 2
    static let gallerySettingsSliderTickOpacity: CGFloat = 0.3
    static let gallerySettingsSliderDragWidth: CGFloat = 4
    static let gallerySettingsSliderDragHeight: CGFloat = 24
    static let gallerySettingsSliderDragCorner: CGFloat = 4
    static let columnCountMin = 4
    static let columnCountMax = 12

    // MARK: Viewer Effects (Figma `84:702` / dither `84:845`)

    /// Effects list / Shader settings panel width.
    static let effectsPanelWidth: CGFloat = 324
    /// Gap between settings block rows (colors / toggles / sliders).
    static let effectsSettingsBlockGap: CGFloat = 6
    /// Gap between selected effect chip and Shader settings (Figma `84:845`).
    static let effectsStackGap: CGFloat = 6
    /// Colour swatch (Figma `86:795`).
    static let effectsColorSwatchSize: CGFloat = 24
    static let effectsColorSwatchCorner: CGFloat = 2
    /// Type open: gap header → options (Figma `85:1018`).
    static let effectsTypeOpenGap: CGFloat = 6
    /// Colour row hex↔swatch gap / trailing inset (Figma `86:793`).
    static let effectsColorInfoGap: CGFloat = 6
    static let effectsColorInfoTrailingInset: CGFloat = 6
    /// Colour-info chip width (Figma `86:793`).
    static let effectsColorInfoWidth: CGFloat = 95
    /// Open colour picker (Figma `86:807`).
    static let effectsColorOpenGap: CGFloat = 6
    static let effectsColorPlaneSize: CGFloat = 232
    static let effectsColorStripWidth: CGFloat = 24
    static let effectsColorStripHeight: CGFloat = 164
    static let effectsColorStripKnobHeight: CGFloat = 4
    static let effectsColorPlaneKnobSize: CGFloat = 12
    static let effectsColorEyedropperHit: CGFloat = 58
    /// Below Effects + Options chrome: 12 + 40 + 6 (settings stack under selected chip).
    static let effectsPanelTopInset: CGFloat = 58
    /// Panel sits left of Effects + Options chips (Figma same row).
    static var effectsPanelTrailingInset: CGFloat {
        chromeCornerInset
            + 40 + chromeChipGap // Options
            + 40 + chromeChipGap // Effects + gap before panel
    }

    // MARK: Search (Figma Open search 4606:5842)

    static let searchFieldWidth: CGFloat = 284
    static let searchFieldHeight: CGFloat = 40
    static let searchFieldPadding: CGFloat = 12
    static let searchFieldFontSize: CGFloat = fontMSize

    // MARK: Add from link (Figma `4666:498` / Looking up `4666:642` / results `4666:751`)

    static let importPanelWidth: CGFloat = 324
    static let importLinkFieldWidth: CGFloat = 284
    /// Below chrome row when content sits under Looking up / Save Folder: 12 + 40 + 6.
    static let importPanelTopInset: CGFloat = 58
    static let importPreviewHeight: CGFloat = 240
    /// Gap between Save Folder and Content panels.
    static let importPanelGap: CGFloat = 6
    /// Gap inside Content: header / files / Download (Figma `4606:6157`).
    static let importContentGap: CGFloat = 12
    /// Gap between file rows.
    static let importFilesGap: CGFloat = 2
    /// Padding around file rows / open preview card (Figma `p-[10px]`).
    static let importRowPadding: CGFloat = 10
    /// Gap between open preview and filename row (Figma `gap-[10px]`).
    static let importPreviewRowGap: CGFloat = 10
    /// Extra hit padding around checkbox / eye (visual icon stays 16).
    static let importControlHitSlop: CGFloat = 10
    /// Looking up → results crossfade.
    static let importPanelFadeDuration: Double = 0.2
    /// Looking up… dots cycle (. → .. → ...).
    static let importLookingUpDotIntervalNanoseconds: UInt64 = 400_000_000
    /// After successful download: show black Download chip, then dismiss (Figma `4606:24367`).
    static let importDismissDelayNanoseconds: UInt64 = 500_000_000
    /// Unsupported link chip → empty field again.
    static let importUnsupportedDismissDelayNanoseconds: UInt64 = 1_000_000_000
    /// Align panel right edge 6px left of Add/link/clipboard slot (Figma `4666:751`).
    static var importPanelTrailingInset: CGFloat {
        chromeCornerInset
            + 40 + chromeChipGap // Grid
            + 40 + chromeChipGap // Search
            + 40 + importPanelGap // Add slot + 6px gap
    }
}
