import AppKit
import SwiftUI

// MARK: - Colour selector

enum EffectsColorField: Hashable {
    case front, back, highlight
}

/// Figma colour-selector (`86:1009`): idle / hover row / open inline picker.
struct EffectColorRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var hexText = ""
    @State private var opacityText = "100%"
    @State private var hue: Double = 0
    @State private var saturation: Double = 0
    @State private var brightness: Double = 1

    @State private var isEyedropperHovered = false

    let title: String
    let field: EffectsColorField
    @Binding var simd: SIMD4<Float>
    @Binding var openField: EffectsColorField?
    var onOpen: () -> Void = {}

    private var isOpen: Bool { openField == field }

    private var swatchColor: Color {
        Color(
            .sRGB,
            red: Double(simd.x),
            green: Double(simd.y),
            blue: Double(simd.z),
            opacity: Double(simd.w)
        )
    }

    var body: some View {
        Group {
            if isOpen {
                openPicker
            } else {
                closedRow
            }
        }
        .animation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.chromeHoverDuration,
                reduceMotion: reduceMotion
            ),
            value: isOpen
        )
        .onAppear { syncFromSIMD() }
        .onChange(of: simd) { _, _ in
            if !isOpen { syncFromSIMD() }
        }
    }

    private var closedRow: some View {
        Button {
            openAnimated()
        } label: {
            // Figma `86:791`: 36pt row — Property at (10,10), colour-info 95×24 trailing inset 6.
            // Don't pad vertically around the 24pt swatch or the title sits lower than open header.
            ZStack {
                HStack {
                    Text(title)
                        .appFont(DesignTokens.pathFontSize)
                        .foregroundStyle(theme.text)
                        .frame(height: DesignTokens.iconSize)
                    Spacer(minLength: 0)
                }
                .padding(.leading, DesignTokens.chromeInnerPadding)

                HStack(spacing: DesignTokens.effectsColorInfoGap) {
                    Text(hexText)
                        .appFont(DesignTokens.pathFontSize)
                        .foregroundStyle(theme.text)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    ZStack {
                        EffectCheckerboardBackground()
                        RoundedRectangle(
                            cornerRadius: DesignTokens.effectsColorSwatchCorner,
                            style: .continuous
                        )
                        .fill(swatchColor)
                    }
                    .frame(
                        width: DesignTokens.effectsColorSwatchSize,
                        height: DesignTokens.effectsColorSwatchSize
                    )
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: DesignTokens.effectsColorSwatchCorner,
                            style: .continuous
                        )
                    )
                }
                .frame(
                    width: DesignTokens.effectsColorInfoWidth,
                    height: DesignTokens.effectsColorSwatchSize
                )
                .padding(.trailing, DesignTokens.effectsColorInfoTrailingInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
            .frame(
                maxWidth: .infinity,
                minHeight: DesignTokens.gallerySettingsSortRowHeight,
                maxHeight: DesignTokens.gallerySettingsSortRowHeight,
                alignment: .leading
            )
            .background(isHovered ? theme.chromeQuietFill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            if hovering { UISoundPlayer.playHover() }
            withAnimation(
                DesignTokens.uiEaseOut(
                    duration: DesignTokens.chromeHoverDuration,
                    reduceMotion: reduceMotion
                )
            ) {
                isHovered = hovering
            }
        }
    }

    private var openPicker: some View {
        VStack(alignment: .leading, spacing: DesignTokens.effectsColorOpenGap) {
            Button {
                closeAnimated()
            } label: {
                HStack {
                    Text(title)
                        .appFont(DesignTokens.pathFontSize)
                        .foregroundStyle(theme.text)
                        .frame(height: DesignTokens.iconSize)
                    Spacer(minLength: 8)
                    Image(systemName: "xmark")
                        .font(.system(size: DesignTokens.iconSize, weight: .medium))
                        .foregroundStyle(theme.text)
                        .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                }
                .padding(DesignTokens.chromeInnerPadding)
                .frame(
                    maxWidth: .infinity,
                    minHeight: DesignTokens.gallerySettingsSortRowHeight,
                    alignment: .leading
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(ChromePressButtonStyle())
            .chromeCursor(.pointingHand)

            HStack(alignment: .top, spacing: DesignTokens.settingsOptionGap) {
                saturationBrightnessPlane
                VStack(spacing: DesignTokens.settingsOptionGap) {
                    HStack(spacing: DesignTokens.settingsOptionGap) {
                        hueStrip
                        opacityStrip
                    }
                    eyedropperButton
                }
            }
            .padding(DesignTokens.chromeInnerPadding)

            hexOpacityRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.chromeQuietFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
    }

    private var saturationBrightnessPlane: some View {
        let size = DesignTokens.effectsColorPlaneSize
        let knob = DesignTokens.effectsColorPlaneKnobSize
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: DesignTokens.effectsColorSwatchCorner, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                .white,
                                Color(hue: hue, saturation: 1, brightness: 1),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                RoundedRectangle(cornerRadius: DesignTokens.effectsColorSwatchCorner, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.clear, .black],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Circle()
                    .strokeBorder(Color.white, lineWidth: 2)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .position(
                        x: min(geo.size.width - knob / 2, max(knob / 2, saturation * geo.size.width)),
                        y: min(
                            geo.size.height - knob / 2,
                            max(knob / 2, (1 - brightness) * geo.size.height)
                        )
                    )
            }
            .clipShape(
                RoundedRectangle(
                    cornerRadius: DesignTokens.effectsColorSwatchCorner,
                    style: .continuous
                )
            )
            .contentShape(Rectangle())
            .chromeCursor(.pointingHand)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        saturation = min(1, max(0, value.location.x / geo.size.width))
                        brightness = min(1, max(0, 1 - value.location.y / geo.size.height))
                        commitHSB()
                    }
            )
        }
        .frame(width: size, height: size)
    }

    private var hueStrip: some View {
        let hues = stride(from: 0.0, through: 1.0, by: 1.0 / 12.0).map {
            Color(hue: $0, saturation: 1, brightness: 1)
        }
        let stripCorner = RoundedRectangle(
            cornerRadius: DesignTokens.effectsColorSwatchCorner,
            style: .circular
        )
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: hues, startPoint: .top, endPoint: .bottom)
                RoundedRectangle(cornerRadius: DesignTokens.effectsColorSwatchCorner, style: .circular)
                    .fill(theme.chromeFill)
                    .frame(
                        width: DesignTokens.effectsColorStripWidth,
                        height: DesignTokens.effectsColorStripKnobHeight
                    )
                    .offset(y: stripKnobY(progress: hue, in: geo.size.height))
            }
            .clipShape(stripCorner)
            .contentShape(stripCorner)
            .chromeCursor(.pointingHand)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        hue = min(1, max(0, value.location.y / geo.size.height))
                        commitHSB()
                    }
            )
        }
        .frame(
            width: DesignTokens.effectsColorStripWidth,
            height: DesignTokens.effectsColorStripHeight
        )
    }

    private var opacityStrip: some View {
        let opaque = Color(hue: hue, saturation: saturation, brightness: brightness)
        let stripCorner = RoundedRectangle(
            cornerRadius: DesignTokens.effectsColorSwatchCorner,
            style: .circular
        )
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                EffectCheckerboardBackground()
                LinearGradient(
                    colors: [opaque, opaque.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RoundedRectangle(cornerRadius: DesignTokens.effectsColorSwatchCorner, style: .circular)
                    .fill(theme.chromeFill)
                    .frame(
                        width: DesignTokens.effectsColorStripWidth,
                        height: DesignTokens.effectsColorStripKnobHeight
                    )
                    .offset(y: stripKnobY(progress: 1 - Double(simd.w), in: geo.size.height))
            }
            .clipShape(stripCorner)
            .contentShape(stripCorner)
            .chromeCursor(.pointingHand)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let alpha = Float(min(1, max(0, 1 - value.location.y / geo.size.height)))
                        simd.w = alpha
                        opacityText = "\(Int((alpha * 100).rounded()))%"
                    }
            )
        }
        .frame(
            width: DesignTokens.effectsColorStripWidth,
            height: DesignTokens.effectsColorStripHeight
        )
    }

    private var eyedropperButton: some View {
        Button {
            pickScreenColor()
        } label: {
            Image(systemName: "eyedropper")
                .font(.system(size: DesignTokens.iconSize, weight: .medium))
                .foregroundStyle(theme.text)
                .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                .padding(DesignTokens.chromeInnerPadding)
                .background(isEyedropperHovered ? theme.chromeFill : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .frame(
            width: DesignTokens.effectsColorEyedropperHit,
            height: DesignTokens.effectsColorEyedropperHit
        )
        .onHover { hovering in
            if hovering { UISoundPlayer.playHover() }
            withAnimation(
                DesignTokens.uiEaseOut(
                    duration: DesignTokens.chromeHoverDuration,
                    reduceMotion: reduceMotion
                )
            ) {
                isEyedropperHovered = hovering
            }
        }
    }

    private var hexOpacityRow: some View {
        HStack {
            Text("Hex")
                .appFont(DesignTokens.pathFontSize)
                .foregroundStyle(theme.text)
                .frame(height: DesignTokens.iconSize)
            Spacer(minLength: 8)
            HStack(spacing: DesignTokens.settingsOptionGap) {
                TextField("", text: $hexText)
                    .appFont(DesignTokens.pathFontSize)
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.plain)
                    .frame(width: 60)
                    .chromeCursor(.iBeam)
                    .onSubmit { commitHexField() }
                TextField("", text: $opacityText)
                    .appFont(DesignTokens.pathFontSize)
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.plain)
                    .frame(width: 40)
                    .chromeCursor(.iBeam)
                    .onSubmit { commitOpacityField() }
            }
        }
        .padding(DesignTokens.chromeInnerPadding)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.gallerySettingsSortRowHeight)
    }

    private func stripKnobY(progress: Double, in height: CGFloat) -> CGFloat {
        let knob = DesignTokens.effectsColorStripKnobHeight
        let raw = progress * height - knob / 2
        return min(height - knob, max(0, raw))
    }

    private func openAnimated() {
        onOpen()
        syncHSBOnly()
        hexText = EffectColorCodec.hexString(from: simd).replacingOccurrences(of: "#", with: "")
        opacityText = "\(Int((simd.w * 100).rounded()))%"
        withAnimation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.chromeHoverDuration,
                reduceMotion: reduceMotion
            )
        ) {
            openField = field
            isHovered = false
        }
    }

    private func closeAnimated() {
        commitHexField()
        commitOpacityField()
        withAnimation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.chromeHoverDuration,
                reduceMotion: reduceMotion
            )
        ) {
            openField = nil
        }
        hexText = EffectColorCodec.hexString(from: simd)
    }

    private func syncFromSIMD() {
        let full = EffectColorCodec.hexString(from: simd)
        hexText = isOpen ? full.replacingOccurrences(of: "#", with: "") : full
        opacityText = "\(Int((simd.w * 100).rounded()))%"
        syncHSBOnly()
    }

    private func commitHSB() {
        let ns = NSColor(
            hue: CGFloat(hue),
            saturation: CGFloat(saturation),
            brightness: CGFloat(brightness),
            alpha: CGFloat(simd.w)
        )
        guard let rgb = ns.usingColorSpace(.sRGB) else { return }
        simd = SIMD4(
            Float(rgb.redComponent),
            Float(rgb.greenComponent),
            Float(rgb.blueComponent),
            simd.w
        )
        hexText = EffectColorCodec.hexString(from: simd).replacingOccurrences(of: "#", with: "")
    }

    private func commitHexField() {
        let raw = hexText.hasPrefix("#") ? hexText : "#\(hexText)"
        guard var parsed = EffectColorCodec.rgba(fromHex: raw) else {
            hexText = EffectColorCodec.hexString(from: simd).replacingOccurrences(of: "#", with: "")
            return
        }
        parsed.w = simd.w
        simd = parsed
        hexText = EffectColorCodec.hexString(from: parsed).replacingOccurrences(of: "#", with: "")
        syncHSBOnly()
    }

    private func commitOpacityField() {
        let digits = opacityText.filter(\.isNumber)
        guard let value = Int(digits) else {
            opacityText = "\(Int((simd.w * 100).rounded()))%"
            return
        }
        let alpha = Float(min(100, max(0, value))) / 100
        simd.w = alpha
        opacityText = "\(Int((alpha * 100).rounded()))%"
    }

    private func syncHSBOnly() {
        let ns = NSColor(
            srgbRed: CGFloat(simd.x),
            green: CGFloat(simd.y),
            blue: CGFloat(simd.z),
            alpha: 1
        )
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        hue = Double(h)
        saturation = Double(s)
        brightness = Double(b)
    }

    private func pickScreenColor() {
        NSColorSampler().show { picked in
            guard let picked, let rgb = picked.usingColorSpace(.sRGB) else { return }
            DispatchQueue.main.async {
                simd = SIMD4(
                    Float(rgb.redComponent),
                    Float(rgb.greenComponent),
                    Float(rgb.blueComponent),
                    simd.w
                )
                syncFromSIMD()
            }
        }
    }
}

/// Light checkerboard under the opacity strip.
struct EffectCheckerboardBackground: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 4
            for y in stride(from: 0, to: size.height, by: cell) {
                for x in stride(from: 0, to: size.width, by: cell) {
                    let odd = (Int(x / cell) + Int(y / cell)) % 2 == 1
                    context.fill(
                        Path(CGRect(x: x, y: y, width: cell, height: cell)),
                        with: .color(odd ? Color.black.opacity(0.12) : Color.white)
                    )
                }
            }
        }
    }
}
