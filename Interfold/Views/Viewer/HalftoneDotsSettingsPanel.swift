import SwiftUI

/// Halftone Dots settings — Paper props on shared Effect controls + Save / Replace.
struct HalftoneDotsSettingsPanel: View {
    @ObservedObject var session: AppSession
    @Environment(\.appTheme) private var theme
    var onSaveAsNew: () -> Void
    var onReplace: () -> Void

    @State private var isTypeMenuOpen = false
    @State private var isGridMenuOpen = false
    @State private var openColorField: EffectsColorField?

    private var settings: Binding<HalftoneDotsSettings> {
        Binding(
            get: { session.effects.halftoneDots },
            set: { session.effects.halftoneDots = $0 }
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
            if !session.effects.halftoneDots.originalColors {
                VStack(spacing: DesignTokens.gallerySettingsSortGap) {
                    EffectColorRow(
                        title: "Front colour",
                        field: .front,
                        simd: settings.colorFront,
                        openField: $openColorField,
                        onOpen: closeMenus
                    )
                    EffectColorRow(
                        title: "Back colour",
                        field: .back,
                        simd: settings.colorBack,
                        openField: $openColorField,
                        onOpen: closeMenus
                    )
                }
            }

            VStack(spacing: DesignTokens.gallerySettingsSortGap) {
                EffectChromeRow(
                    title: "Original Colors",
                    isSelected: session.effects.halftoneDots.originalColors
                ) {
                    session.effects.halftoneDots.originalColors.toggle()
                }
                EffectChromeRow(
                    title: "Inverted",
                    isSelected: session.effects.halftoneDots.inverted
                ) {
                    session.effects.halftoneDots.inverted.toggle()
                }
            }

            VStack(spacing: DesignTokens.gallerySettingsSortGap) {
                continuousSlider(
                    title: "Size",
                    value: settings.size,
                    range: HalftoneDotsSettings.sizeRange
                )
                continuousSlider(
                    title: "Radius",
                    value: settings.radius,
                    range: HalftoneDotsSettings.radiusRange
                )
                continuousSlider(
                    title: "Contrast",
                    value: settings.contrast,
                    range: HalftoneDotsSettings.unitRange
                )
                continuousSlider(
                    title: "Grain mixer",
                    value: settings.grainMixer,
                    range: HalftoneDotsSettings.unitRange
                )
                continuousSlider(
                    title: "Grain overlay",
                    value: settings.grainOverlay,
                    range: HalftoneDotsSettings.unitRange
                )
                continuousSlider(
                    title: "Grain size",
                    value: settings.grainSize,
                    range: HalftoneDotsSettings.unitRange
                )

                EffectLabeledMenuRow(
                    propertyTitle: "Type",
                    options: HalftoneDotsSettings.DotType.menuOrder,
                    selection: settings.type,
                    isMenuOpen: $isTypeMenuOpen,
                    onOpen: {
                        openColorField = nil
                        isGridMenuOpen = false
                    }
                )
                EffectLabeledMenuRow(
                    propertyTitle: "Grid",
                    options: HalftoneDotsSettings.Grid.menuOrder,
                    selection: settings.grid,
                    isMenuOpen: $isGridMenuOpen,
                    onOpen: {
                        openColorField = nil
                        isTypeMenuOpen = false
                    }
                )
            }
        }
    }

    private func continuousSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        EffectContinuousSlider(
            title: title,
            value: Binding(
                get: {
                    min(range.upperBound, max(range.lowerBound, value.wrappedValue))
                },
                set: { value.wrappedValue = $0 }
            ),
            range: range
        )
    }

    private func closeMenus() {
        isTypeMenuOpen = false
        isGridMenuOpen = false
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
