import CoreGraphics
import Foundation

struct GalleryLayoutSettings: Equatable, Sendable {
    var columns: Int
    var margin: CGFloat
    var gutter: CGFloat

    static let `default` = GalleryLayoutSettings(columns: 10, margin: 12, gutter: 24)

    /// Discrete steps for Grid size slider (`84:1387`; 4…12 → 9 ticks).
    static var columnCountRange: ClosedRange<Int> {
        DesignTokens.columnCountMin...DesignTokens.columnCountMax
    }

    func cellSide(forContainerWidth width: CGFloat) -> CGFloat {
        let cols = CGFloat(max(columns, 1))
        let totalGutters = gutter * (cols - 1)
        let usable = width - margin * 2 - totalGutters
        return max(floor(usable / cols), 1)
    }
}
