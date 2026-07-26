import AppKit
import Foundation
import SwiftUI

/// Paper Image Dithering params. Defaults match shaders.paper.design.
struct ImageDitheringSettings: Equatable, Sendable {
    enum DitherType: Int, CaseIterable, Identifiable, Sendable, EffectMenuOption {
        case random = 1
        case bayer2x2 = 2
        case bayer4x4 = 3
        case bayer8x8 = 4

        var id: Int { rawValue }

        var label: String {
            switch self {
            case .random: return "Random"
            case .bayer2x2: return "2x2"
            case .bayer4x4: return "4x4"
            case .bayer8x8: return "8x8"
            }
        }

        /// Figma Type menu order (`85:957` / open `85:1018`): 8x8, 4x4, 2x2, Random.
        static var menuOrder: [DitherType] {
            [.bayer8x8, .bayer4x4, .bayer2x2, .random]
        }
    }

    static let sizeRange: ClosedRange<Double> = 1...20
    static let colorStepsRange = 1...7

    var type: DitherType
    /// Pixel size of dithering grid (screen-space).
    var size: Double
    var colorSteps: Int
    var originalColors: Bool
    var inverted: Bool
    var colorFront: SIMD4<Float>
    var colorBack: SIMD4<Float>
    var colorHighlight: SIMD4<Float>

    /// Defaults: Original Colors on; B/W palette ready when toggled off.
    static let `default` = ImageDitheringSettings(
        type: .bayer8x8,
        size: 2,
        colorSteps: 2,
        originalColors: true,
        inverted: false,
        colorFront: EffectColorCodec.rgba(hex: 0xFFFFFF),
        colorBack: EffectColorCodec.rgba(hex: 0x000000),
        colorHighlight: EffectColorCodec.rgba(hex: 0xFFFFFF)
    )

    static func rgba(hex: UInt32, alpha: Float = 1) -> SIMD4<Float> {
        EffectColorCodec.rgba(hex: hex, alpha: alpha)
    }

    static func hexString(from color: SIMD4<Float>) -> String {
        EffectColorCodec.hexString(from: color)
    }

    static func rgba(fromHex string: String) -> SIMD4<Float>? {
        EffectColorCodec.rgba(fromHex: string)
    }

    var frontColor: Color {
        get { Color(simd: colorFront) }
        set { colorFront = newValue.simdRGBA }
    }

    var backColor: Color {
        get { Color(simd: colorBack) }
        set { colorBack = newValue.simdRGBA }
    }

    var highlightColor: Color {
        get { Color(simd: colorHighlight) }
        set { colorHighlight = newValue.simdRGBA }
    }
}

private extension Color {
    init(simd: SIMD4<Float>) {
        self.init(
            .sRGB,
            red: Double(simd.x),
            green: Double(simd.y),
            blue: Double(simd.z),
            opacity: Double(simd.w)
        )
    }

    var simdRGBA: SIMD4<Float> {
        let ns = NSColor(self)
        guard let rgb = ns.usingColorSpace(.sRGB) else {
            return SIMD4(0.55, 0.55, 0.55, 1)
        }
        return SIMD4(
            Float(rgb.redComponent),
            Float(rgb.greenComponent),
            Float(rgb.blueComponent),
            Float(rgb.alphaComponent)
        )
    }
}
