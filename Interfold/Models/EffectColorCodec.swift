import Foundation

enum EffectColorCodec {
    static func rgba(hex: UInt32, alpha: Float = 1) -> SIMD4<Float> {
        let r = Float((hex >> 16) & 0xFF) / 255
        let g = Float((hex >> 8) & 0xFF) / 255
        let b = Float(hex & 0xFF) / 255
        return SIMD4(r, g, b, alpha)
    }

    static func hexString(from color: SIMD4<Float>) -> String {
        let r = Int((color.x * 255).rounded())
        let g = Int((color.y * 255).rounded())
        let b = Int((color.z * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Parses `#RGB` / `#RRGGBB` / `RGB` / `RRGGBB`. Returns nil if invalid.
    static func rgba(fromHex string: String) -> SIMD4<Float>? {
        var hex = string.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 3 || hex.count == 6,
              hex.allSatisfy(\.isHexDigit) else { return nil }
        if hex.count == 3 {
            hex = hex.map { "\($0)\($0)" }.joined()
        }
        guard let value = UInt32(hex, radix: 16) else { return nil }
        return rgba(hex: value)
    }
}
