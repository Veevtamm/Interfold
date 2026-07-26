import AppKit
import SwiftUI

/// Figma Grid size slider (`84:1722`): selected progress + ticks + drag-bar;
/// quiet unfilled track only while hovered.
struct GridSizeSlider: NSViewRepresentable {
    @Binding var value: Int
    /// Unfilled track (`chromeQuietFill` / Figma hover `#e2e2e1`).
    var trackFill: NSColor
    /// Filled range behind the thumb (`chromeSelectedFill` / `#2b2b2b`).
    var progressFill: NSColor
    var markFill: NSColor
    /// Light theme: plusLighter. Dark theme: plusDarker.
    var markUsesPlusLighter: Bool

    func makeNSView(context: Context) -> GridSizeSliderNSView {
        let view = GridSizeSliderNSView()
        view.onChange = { newValue in
            if value != newValue {
                value = newValue
            }
        }
        view.configure(
            value: value,
            range: GalleryLayoutSettings.columnCountRange,
            trackFill: trackFill,
            progressFill: progressFill,
            markFill: markFill,
            markUsesPlusLighter: markUsesPlusLighter
        )
        return view
    }

    func updateNSView(_ nsView: GridSizeSliderNSView, context: Context) {
        nsView.onChange = { newValue in
            if value != newValue {
                value = newValue
            }
        }
        nsView.configure(
            value: value,
            range: GalleryLayoutSettings.columnCountRange,
            trackFill: trackFill,
            progressFill: progressFill,
            markFill: markFill,
            markUsesPlusLighter: markUsesPlusLighter
        )
    }
}

final class GridSizeSliderNSView: NSView {
    var onChange: ((Int) -> Void)?

    private var value = DesignTokens.columnCountMin
    private var range = DesignTokens.columnCountMin...DesignTokens.columnCountMax
    private var trackFill: NSColor = .controlBackgroundColor
    private var progressFill: NSColor = .labelColor
    private var markFill: NSColor = .secondaryLabelColor
    private var markUsesPlusLighter = true
    private var hoveredTick: Int?
    /// Quiet unfilled track only while the pointer is over the slider (Figma hover).
    private var isHovered = false

    private var stepCount: Int { range.upperBound - range.lowerBound }

    override var mouseDownCanMoveWindow: Bool { false }
    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.activeInKeyWindow, .mouseMoved, .inVisibleRect, .mouseEnteredAndExited],
                owner: self,
                userInfo: nil
            )
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        value: Int,
        range: ClosedRange<Int>,
        trackFill: NSColor,
        progressFill: NSColor,
        markFill: NSColor,
        markUsesPlusLighter: Bool
    ) {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        let needsDisplay =
            self.value != clamped
            || self.range != range
            || self.trackFill != trackFill
            || self.progressFill != progressFill
            || self.markFill != markFill
            || self.markUsesPlusLighter != markUsesPlusLighter
        self.value = clamped
        self.range = range
        self.trackFill = trackFill
        self.progressFill = progressFill
        self.markFill = markFill
        self.markUsesPlusLighter = markUsesPlusLighter
        if needsDisplay {
            self.needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }

        let corner = DesignTokens.chromeInnerCorner
        let trackPath = NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner)
        // Unfilled quiet track only on hover — idle shows progress chip alone.
        if isHovered {
            trackFill.setFill()
            trackPath.fill()
        }

        let stepsBounds = stepsRect(in: bounds)
        let tickCenters = tickCenterXs(in: stepsBounds)
        let stepIndex = min(max(value - range.lowerBound, 0), max(tickCenters.count - 1, 0))
        let centerX = tickCenters[stepIndex]
        let dragW = DesignTokens.gallerySettingsSliderDragWidth
        let padX = DesignTokens.gallerySettingsSliderPaddingX

        // Figma `slider bg`: from track leading edge through drag-bar + trailing pad
        // (value 8 → width 102 on 192 track; max → full width).
        let fillWidth = min(
            bounds.width,
            max(
                0,
                padX + (centerX - stepsBounds.minX) + dragW / 2 + padX
            )
        )
        if fillWidth > 0 {
            NSGraphicsContext.saveGraphicsState()
            trackPath.addClip()
            let progressRect = NSRect(
                x: bounds.minX,
                y: bounds.minY,
                width: fillWidth,
                height: bounds.height
            )
            progressFill.setFill()
            NSBezierPath(roundedRect: progressRect, xRadius: corner, yRadius: corner).fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        let tickH = DesignTokens.gallerySettingsSliderTickHeight
        let tickW = DesignTokens.gallerySettingsSliderTickWidth
        let tickY = stepsBounds.midY - tickH / 2

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation =
            markUsesPlusLighter ? .plusLighter : .plusDarker

        for (index, x) in tickCenters.enumerated() {
            let rect = NSRect(
                x: x - tickW / 2,
                y: tickY,
                width: tickW,
                height: tickH
            )
            let alpha: CGFloat =
                hoveredTick == index
                ? min(DesignTokens.gallerySettingsSliderTickOpacity + 0.25, 1)
                : DesignTokens.gallerySettingsSliderTickOpacity
            markFill.withAlphaComponent(alpha).setFill()
            NSBezierPath(
                roundedRect: rect,
                xRadius: DesignTokens.gallerySettingsSliderTickCorner,
                yRadius: DesignTokens.gallerySettingsSliderTickCorner
            ).fill()
        }

        let dragH = DesignTokens.gallerySettingsSliderDragHeight
        let dragRect = NSRect(
            x: centerX - dragW / 2,
            y: stepsBounds.midY - dragH / 2,
            width: dragW,
            height: dragH
        )
        markFill.setFill()
        NSBezierPath(
            roundedRect: dragRect,
            xRadius: DesignTokens.gallerySettingsSliderDragCorner,
            yRadius: DesignTokens.gallerySettingsSliderDragCorner
        ).fill()

        NSGraphicsContext.restoreGraphicsState()
    }

    override func mouseDown(with event: NSEvent) {
        updateValue(at: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseDragged(with event: NSEvent) {
        updateValue(at: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isHovered else { return }
        isHovered = true
        UISoundPlayer.playHover()
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        if !isHovered {
            isHovered = true
            needsDisplay = true
        }
        updateHoveredTick(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        var dirty = false
        if isHovered {
            isHovered = false
            dirty = true
        }
        if hoveredTick != nil {
            hoveredTick = nil
            dirty = true
        }
        if dirty {
            needsDisplay = true
        }
    }

    private func updateHoveredTick(at point: NSPoint) {
        let stepsBounds = stepsRect(in: bounds)
        let centers = tickCenterXs(in: stepsBounds)
        let tickH = DesignTokens.gallerySettingsSliderTickHeight
        let tickY = stepsBounds.midY - tickH / 2
        var next: Int?
        for (index, x) in centers.enumerated() {
            let hit = NSRect(x: x - 6, y: tickY - 4, width: 12, height: tickH + 8)
            if hit.contains(point) {
                next = index
                break
            }
        }
        if next != hoveredTick {
            hoveredTick = next
            if next != nil {
                UISoundPlayer.playHover()
            }
            needsDisplay = true
        }
    }

    private func updateValue(at x: CGFloat) {
        let stepsBounds = stepsRect(in: bounds)
        let centers = tickCenterXs(in: stepsBounds)
        guard let first = centers.first, let last = centers.last, last > first else { return }
        let clampedX = min(max(x, first), last)
        let ratio = (clampedX - first) / (last - first)
        let stepped = range.lowerBound + Int((ratio * CGFloat(stepCount)).rounded())
        let next = min(max(stepped, range.lowerBound), range.upperBound)
        if value != next {
            value = next
            onChange?(next)
            UISoundPlayer.playHover()
            needsDisplay = true
        }
    }

    /// Figma `stepts`: full width minus slider px, height 24, vertically padded.
    private func stepsRect(in bounds: NSRect) -> NSRect {
        NSRect(
            x: bounds.minX + DesignTokens.gallerySettingsSliderPaddingX,
            y: bounds.minY + DesignTokens.gallerySettingsSliderPaddingY,
            width: max(bounds.width - DesignTokens.gallerySettingsSliderPaddingX * 2, 0),
            height: DesignTokens.gallerySettingsSliderDragHeight
        )
    }

    /// Tick / drag centers: Figma 9 steps (4…12), end inset = drag-bar half-width.
    private func tickCenterXs(in stepsBounds: NSRect) -> [CGFloat] {
        let count = stepCount + 1
        guard count > 1 else { return [stepsBounds.midX] }
        let endInset = DesignTokens.gallerySettingsSliderDragWidth / 2
        let travel = max(stepsBounds.width - endInset * 2, 0)
        return (0..<count).map { index in
            stepsBounds.minX + endInset + CGFloat(index) / CGFloat(stepCount) * travel
        }
    }
}
