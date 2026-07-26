import AppKit
import SwiftUI

/// Figma Color steps (`85:777`): selected chip hugs Property title; ticks + drag in trailing zone.
struct EffectStepSlider: View {
    @Environment(\.appTheme) private var theme

    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        EffectLabeledSliderNSView(
            title: "\(title): \(value)",
            reservedTitle: reservedTitle,
            progress: progress,
            tickCount: range.upperBound - range.lowerBound + 1,
            trackFill: NSColor(theme.chromeQuietFill),
            progressFill: NSColor(theme.chromeSelectedFill),
            labelOnFillColor: NSColor(theme.chromeSelectedText),
            markFill: NSColor(theme.chromeMuted),
            markUsesPlusLighter: theme == .light,
            onDrag: { fraction in
                let steps = range.upperBound - range.lowerBound
                let index = Int((fraction * CGFloat(steps)).rounded())
                let next = min(range.upperBound, max(range.lowerBound, range.lowerBound + index))
                if value != next {
                    value = next
                }
            }
        )
        .frame(height: DesignTokens.gallerySettingsSortRowHeight)
        .chromeCursor(.resizeLeftRight)
    }

    /// Widest label for this slider only (so «1» → «7» doesn't nudge the track).
    private var reservedTitle: String {
        let candidates = (range.lowerBound...range.upperBound).map { "\(title): \($0)" }
        return widestLabel(candidates) ?? "\(title): \(range.upperBound)"
    }

    private var progress: CGFloat {
        let steps = max(range.upperBound - range.lowerBound, 1)
        return CGFloat(value - range.lowerBound) / CGFloat(steps)
    }
}

/// Figma Size (`85:789`): same chip-hug layout, continuous (no ticks). No trailing counter —
/// value is in the title (`Size: 2`).
struct EffectContinuousSlider: View {
    @Environment(\.appTheme) private var theme

    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        EffectLabeledSliderNSView(
            title: "\(title): \(Self.valueLabel(value))",
            reservedTitle: reservedTitle,
            progress: progress,
            tickCount: 0,
            trackFill: NSColor(theme.chromeQuietFill),
            progressFill: NSColor(theme.chromeSelectedFill),
            labelOnFillColor: NSColor(theme.chromeSelectedText),
            markFill: NSColor(theme.chromeMuted),
            markUsesPlusLighter: theme == .light,
            onDrag: { fraction in
                let next = range.lowerBound + Double(fraction) * (range.upperBound - range.lowerBound)
                let clamped = min(range.upperBound, max(range.lowerBound, next))
                let snapped = (clamped * 10).rounded() / 10
                if abs(value - snapped) > 0.001 {
                    value = snapped
                }
            }
        )
        .frame(height: DesignTokens.gallerySettingsSortRowHeight)
        .chromeCursor(.resizeLeftRight)
    }

    private var progress: CGFloat {
        let span = max(range.upperBound - range.lowerBound, 0.001)
        return CGFloat((value - range.lowerBound) / span)
    }

    /// Reserve for this title + widest measured value in range (not char-count).
    private var reservedTitle: String {
        var labels = [range.lowerBound, range.upperBound].map { "\(title): \(Self.valueLabel($0))" }
        var cursor = (range.lowerBound * 10).rounded() / 10
        let end = range.upperBound + 0.001
        var guardCount = 0
        while cursor <= end, guardCount < 64 {
            labels.append("\(title): \(Self.valueLabel(cursor))")
            cursor = ((cursor + 0.1) * 10).rounded() / 10
            guardCount += 1
        }
        return widestLabel(labels) ?? labels[0]
    }

    /// Whole numbers without decimals; otherwise one digit (`0.5`, `1.3`).
    static func valueLabel(_ value: Double) -> String {
        let snapped = (value * 10).rounded() / 10
        if abs(snapped - snapped.rounded()) < 0.001 {
            return String(Int(snapped.rounded()))
        }
        return String(format: "%.1f", snapped)
    }
}

private func widestLabel(_ labels: [String]) -> String? {
    labels.max(by: {
        AppFont.textWidth($0, size: DesignTokens.pathFontSize)
            < AppFont.textWidth($1, size: DesignTokens.pathFontSize)
    })
}

private struct EffectLabeledSliderNSView: NSViewRepresentable {
    var title: String
    var reservedTitle: String
    var progress: CGFloat
    var tickCount: Int
    var trackFill: NSColor
    var progressFill: NSColor
    var labelOnFillColor: NSColor
    var markFill: NSColor
    var markUsesPlusLighter: Bool
    var onDrag: (CGFloat) -> Void

    func makeNSView(context: Context) -> EffectLabeledSliderView {
        let view = EffectLabeledSliderView()
        view.onDrag = onDrag
        view.configure(
            title: title,
            reservedTitle: reservedTitle,
            progress: progress,
            tickCount: tickCount,
            trackFill: trackFill,
            progressFill: progressFill,
            labelOnFillColor: labelOnFillColor,
            markFill: markFill,
            markUsesPlusLighter: markUsesPlusLighter
        )
        return view
    }

    func updateNSView(_ nsView: EffectLabeledSliderView, context: Context) {
        nsView.onDrag = onDrag
        nsView.configure(
            title: title,
            reservedTitle: reservedTitle,
            progress: progress,
            tickCount: tickCount,
            trackFill: trackFill,
            progressFill: progressFill,
            labelOnFillColor: labelOnFillColor,
            markFill: markFill,
            markUsesPlusLighter: markUsesPlusLighter
        )
    }
}

final class EffectLabeledSliderView: NSView {
    var onDrag: ((CGFloat) -> Void)?

    private var title = ""
    private var reservedTitle = ""
    private var progress: CGFloat = 0
    private var tickCount = 0
    private var trackFill: NSColor = .controlBackgroundColor
    private var progressFill: NSColor = .labelColor
    private var labelOnFillColor: NSColor = .white
    private var markFill: NSColor = .secondaryLabelColor
    private var markUsesPlusLighter = true
    private var hoveredTick: Int?
    /// Quiet unfilled track only while hovered (same as Grid size).
    private var isHovered = false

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
    required init?(coder: NSCoder) { fatalError() }

    func configure(
        title: String,
        reservedTitle: String,
        progress: CGFloat,
        tickCount: Int,
        trackFill: NSColor,
        progressFill: NSColor,
        labelOnFillColor: NSColor,
        markFill: NSColor,
        markUsesPlusLighter: Bool
    ) {
        self.title = title
        self.reservedTitle = reservedTitle
        self.progress = min(1, max(0, progress))
        self.tickCount = tickCount
        self.trackFill = trackFill
        self.progressFill = progressFill
        self.labelOnFillColor = labelOnFillColor
        self.markFill = markFill
        self.markUsesPlusLighter = markUsesPlusLighter
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }

        let metrics = measureLabel()
        let minFillWidth = metrics.minFillWidth
        let stepsBounds = stepsRect(in: bounds, propertyEndX: metrics.propertyEndX)
        let centerX = dragCenterX(in: stepsBounds)
        let dragW = DesignTokens.gallerySettingsSliderDragWidth
        let padX = DesignTokens.gallerySettingsSliderPaddingX
        let corner = DesignTokens.chromeInnerCorner
        let trackPath = NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner)

        if isHovered {
            trackFill.setFill()
            trackPath.fill()
        }

        // Chip grows from leading edge; hugs Property title only.
        let naturalFill = centerX - bounds.minX + dragW / 2 + padX
        let fillWidth = min(bounds.width, max(minFillWidth, naturalFill))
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

        drawLabel(metrics: metrics, in: bounds)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation =
            markUsesPlusLighter ? .plusLighter : .plusDarker

        if tickCount > 1 {
            let tickCenters = tickCenterXs(in: stepsBounds)
            let tickH = DesignTokens.gallerySettingsSliderTickHeight
            let tickW = DesignTokens.gallerySettingsSliderTickWidth
            let tickY = stepsBounds.midY - tickH / 2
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

    private struct LabelMetrics {
        var propertyEndX: CGFloat
        var titleSize: NSSize
        var minFillWidth: CGFloat
        var titleFont: NSFont
    }

    private func measureLabel() -> LabelMetrics {
        let pad = DesignTokens.chromeInnerPadding
        let titleFont = AppFont.nsFont(size: DesignTokens.pathFontSize)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .kern: AppFont.tracking(for: DesignTokens.pathFontSize),
        ]
        let titleSize = (title as NSString).size(withAttributes: attrs)
        let reservedSize = (reservedTitle as NSString).size(withAttributes: attrs)
        // Only this slider's widest «Title: value» — no global Grain-overlay slot.
        let labelWidth = max(titleSize.width, ceil(reservedSize.width))
        let propertyEndX = pad + labelWidth
        let stepsLeading = propertyEndX + DesignTokens.settingsOptionGap
        let minFillWidth = ceil(
            stepsLeading
                + DesignTokens.gallerySettingsSliderDragWidth
                + DesignTokens.gallerySettingsSliderPaddingX
        )
        return LabelMetrics(
            propertyEndX: propertyEndX,
            titleSize: titleSize,
            minFillWidth: minFillWidth,
            titleFont: titleFont
        )
    }

    private func drawLabel(metrics: LabelMetrics, in bounds: NSRect) {
        let pad = DesignTokens.chromeInnerPadding
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: metrics.titleFont,
            .foregroundColor: labelOnFillColor,
            .kern: AppFont.tracking(for: DesignTokens.pathFontSize),
        ]
        let titleY = (bounds.height - metrics.titleSize.height) / 2
        (title as NSString).draw(at: NSPoint(x: pad, y: titleY), withAttributes: titleAttrs)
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
            UISoundPlayer.playHover()
            needsDisplay = true
        }
        updateHoveredTick(at: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseExited(with event: NSEvent) {
        if isHovered {
            isHovered = false
            needsDisplay = true
        }
        if hoveredTick != nil {
            hoveredTick = nil
            needsDisplay = true
        }
    }

    private func updateHoveredTick(at x: CGFloat) {
        guard tickCount > 1 else { return }
        let metrics = measureLabel()
        let stepsBounds = stepsRect(in: bounds, propertyEndX: metrics.propertyEndX)
        let centers = tickCenterXs(in: stepsBounds)
        var nearest: Int?
        var best = CGFloat.greatestFiniteMagnitude
        for (index, cx) in centers.enumerated() {
            let d = abs(cx - x)
            if d < best {
                best = d
                nearest = index
            }
        }
        if nearest != hoveredTick {
            hoveredTick = nearest
            needsDisplay = true
        }
    }

    private func updateValue(at x: CGFloat) {
        let metrics = measureLabel()
        let stepsBounds = stepsRect(in: bounds, propertyEndX: metrics.propertyEndX)
        let first = stepsBounds.minX + DesignTokens.gallerySettingsSliderDragWidth / 2
        let last = stepsBounds.maxX - DesignTokens.gallerySettingsSliderDragWidth / 2
        guard last > first else { return }
        let clampedX = min(max(x, first), last)
        let fraction = (clampedX - first) / (last - first)
        onDrag?(fraction)
        needsDisplay = true
    }

    private func stepsRect(in bounds: NSRect, propertyEndX: CGFloat) -> NSRect {
        let padY = DesignTokens.gallerySettingsSliderPaddingY
        let padX = DesignTokens.gallerySettingsSliderPaddingX
        let leading = propertyEndX + DesignTokens.settingsOptionGap
        return NSRect(
            x: leading,
            y: padY,
            width: max(0, bounds.width - leading - padX),
            height: bounds.height - padY * 2
        )
    }

    private func dragCenterX(in stepsBounds: NSRect) -> CGFloat {
        let first = stepsBounds.minX + DesignTokens.gallerySettingsSliderDragWidth / 2
        let last = stepsBounds.maxX - DesignTokens.gallerySettingsSliderDragWidth / 2
        return first + (last - first) * progress
    }

    private func tickCenterXs(in stepsBounds: NSRect) -> [CGFloat] {
        guard tickCount > 1 else { return [] }
        let first = stepsBounds.minX + DesignTokens.gallerySettingsSliderDragWidth / 2
        let last = stepsBounds.maxX - DesignTokens.gallerySettingsSliderDragWidth / 2
        let span = last - first
        return (0..<tickCount).map { index in
            first + span * CGFloat(index) / CGFloat(tickCount - 1)
        }
    }
}
