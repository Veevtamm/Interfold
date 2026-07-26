import SwiftUI

/// Figma Shader settings (`84:845`) — Image Dithering controls + Save / Replace.
struct ImageDitheringSettingsPanel: View {
    @ObservedObject var session: AppSession
    @Environment(\.appTheme) private var theme
    var onSaveAsNew: () -> Void
    var onReplace: () -> Void

    @State private var isTypeMenuOpen = false
    @State private var openColorField: EffectsColorField?

    private var settings: Binding<ImageDitheringSettings> {
        Binding(
            get: { session.effects.imageDithering },
            set: { session.effects.imageDithering = $0 }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.importContentGap) {
            Text("Shader settings")
                .appFont(DesignTokens.pathFontSize)
                .foregroundStyle(theme.text)
                .padding(DesignTokens.chromeInnerPadding)
                .frame(maxWidth: .infinity, minHeight: DesignTokens.gallerySettingsSortRowHeight, alignment: .leading)

            settingsBlock
            actionButtons
        }
        .padding(DesignTokens.chromeShellPadding)
        .frame(width: DesignTokens.effectsPanelWidth, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: DesignTokens.settingsPanelCorner, style: .continuous)
                .fill(theme.chromeFill)
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.settingsPanelCorner, style: .continuous))
    }

    private var settingsBlock: some View {
        VStack(alignment: .leading, spacing: DesignTokens.effectsSettingsBlockGap) {
            if !session.effects.imageDithering.originalColors {
                VStack(spacing: DesignTokens.gallerySettingsSortGap) {
                    EffectColorRow(
                        title: "Front colour",
                        field: .front,
                        simd: settings.colorFront,
                        openField: $openColorField,
                        onOpen: { isTypeMenuOpen = false }
                    )
                    EffectColorRow(
                        title: "Back colour",
                        field: .back,
                        simd: settings.colorBack,
                        openField: $openColorField,
                        onOpen: { isTypeMenuOpen = false }
                    )
                    EffectColorRow(
                        title: "Highlight colour",
                        field: .highlight,
                        simd: settings.colorHighlight,
                        openField: $openColorField,
                        onOpen: { isTypeMenuOpen = false }
                    )
                }
            }

            VStack(spacing: DesignTokens.gallerySettingsSortGap) {
                EffectChromeRow(
                    title: "Original Colors",
                    isSelected: session.effects.imageDithering.originalColors
                ) {
                    session.effects.imageDithering.originalColors.toggle()
                }
                EffectChromeRow(
                    title: "Inverted",
                    isSelected: session.effects.imageDithering.inverted
                ) {
                    session.effects.imageDithering.inverted.toggle()
                }
            }

            VStack(spacing: DesignTokens.gallerySettingsSortGap) {
                EffectStepSlider(
                    title: "Color steps",
                    value: Binding(
                        get: { session.effects.imageDithering.colorSteps },
                        set: { session.effects.imageDithering.colorSteps = $0 }
                    ),
                    range: ImageDitheringSettings.colorStepsRange
                )
                EffectContinuousSlider(
                    title: "Size",
                    value: Binding(
                        get: {
                            min(
                                ImageDitheringSettings.sizeRange.upperBound,
                                max(ImageDitheringSettings.sizeRange.lowerBound, session.effects.imageDithering.size)
                            )
                        },
                        set: { session.effects.imageDithering.size = $0 }
                    ),
                    range: ImageDitheringSettings.sizeRange
                )
                EffectLabeledMenuRow(
                    propertyTitle: "Type",
                    options: ImageDitheringSettings.DitherType.menuOrder,
                    selection: settings.type,
                    isMenuOpen: $isTypeMenuOpen,
                    onOpen: { openColorField = nil }
                )
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: DesignTokens.gallerySettingsSortGap) {
            EffectActionButton(
                systemName: "arrow.down.to.line",
                title: "Save as new",
                action: onSaveAsNew
            )
            EffectActionButton(
                systemName: "arrow.2.squarepath",
                title: "Replace",
                action: onReplace
            )
        }
        .disabled(session.effects.isEffectExportInFlight)
        .opacity(session.effects.isEffectExportInFlight ? 0.5 : 1)
    }
}
