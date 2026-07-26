import Foundation

/// Paper Halftone Dots params. Defaults match shaders.paper.design/halftone-dots.
struct HalftoneDotsSettings: Equatable, Sendable {
    enum DotType: Int, CaseIterable, Identifiable, Sendable, EffectMenuOption {
        case classic = 0
        case gooey = 1
        case holes = 2
        case soft = 3

        var id: Int { rawValue }

        var label: String {
            switch self {
            case .classic: return "Classic"
            case .gooey: return "Gooey"
            case .holes: return "Holes"
            case .soft: return "Soft"
            }
        }

        static var menuOrder: [DotType] { [.classic, .gooey, .holes, .soft] }
    }

    enum Grid: Int, CaseIterable, Identifiable, Sendable, EffectMenuOption {
        case square = 0
        case hex = 1

        var id: Int { rawValue }

        var label: String {
            switch self {
            case .square: return "Square"
            case .hex: return "Hex"
            }
        }

        static var menuOrder: [Grid] { [.square, .hex] }
    }

    static let sizeRange: ClosedRange<Double> = 0...1
    static let radiusRange: ClosedRange<Double> = 0...2
    static let unitRange: ClosedRange<Double> = 0...1

    var type: DotType
    var grid: Grid
    /// Grid size relative to the image box (0…1).
    var size: Double
    /// Maximum dot size relative to grid cell (0…2).
    var radius: Double
    var contrast: Double
    var grainMixer: Double
    var grainOverlay: Double
    var grainSize: Double
    var originalColors: Bool
    var inverted: Bool
    var colorFront: SIMD4<Float>
    var colorBack: SIMD4<Float>

    /// Paper demo defaults: gooey + hex, palette Front `#2B2B2B` / Back `#F2F1E8`.
    static let `default` = HalftoneDotsSettings(
        type: .gooey,
        grid: .hex,
        size: 0.5,
        radius: 1.25,
        contrast: 0.4,
        grainMixer: 0.2,
        grainOverlay: 0.2,
        grainSize: 0.5,
        originalColors: false,
        inverted: false,
        colorFront: EffectColorCodec.rgba(hex: 0x2B2B2B),
        colorBack: EffectColorCodec.rgba(hex: 0xF2F1E8)
    )
}
