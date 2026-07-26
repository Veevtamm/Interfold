import AppKit
import SwiftUI

/// Shared chrome text shell — 40pt pill, text optically centered (Geist Mono AppKit metrics).
struct ChromeTextInputShell: View {
    @Environment(\.appTheme) private var theme
    @Binding var text: String
    @Binding var isFocused: Bool

    var width: CGFloat
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous)
                .fill(theme.chromeFill)

            ChromeFigmaTextField(
                text: $text,
                isFocused: $isFocused,
                fontSize: DesignTokens.searchFieldFontSize,
                textColor: NSColor(theme.text),
                fillColor: NSColor(theme.chromeFill),
                colorScheme: theme.colorScheme,
                onSubmit: onSubmit
            )
        }
        .frame(width: width, height: DesignTokens.searchFieldHeight)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
        .chromeCursor(.iBeam)
    }
}

struct ChromeFigmaTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool

    var fontSize: CGFloat
    var textColor: NSColor
    var fillColor: NSColor
    var colorScheme: ColorScheme
    var onSubmit: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> ChromeFigmaTextFieldView {
        let view = ChromeFigmaTextFieldView()
        view.coordinator = context.coordinator
        context.coordinator.view = view
        view.apply(
            text: text,
            fontSize: fontSize,
            textColor: textColor,
            fillColor: fillColor,
            colorScheme: colorScheme
        )
        return view
    }

    func updateNSView(_ view: ChromeFigmaTextFieldView, context: Context) {
        context.coordinator.parent = self
        view.coordinator = context.coordinator
        view.apply(
            text: text,
            fontSize: fontSize,
            textColor: textColor,
            fillColor: fillColor,
            colorScheme: colorScheme
        )
        view.syncFocus(isFocused)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ChromeFigmaTextField
        weak var view: ChromeFigmaTextFieldView?

        init(_ parent: ChromeFigmaTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            view?.prepareEditor()
            if !parent.isFocused {
                parent.isFocused = true
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            if parent.isFocused {
                parent.isFocused = false
            }
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onSubmit?()
                return true
            }
            return false
        }
    }
}

/// Single NSTextField filling the 40pt shell. Text rect = natural Geist line, centered + optical nudge.
final class ChromeFigmaTextFieldView: NSView {
    override var isFlipped: Bool { true }

    private let field = NSTextField(string: "")
    /// Pill fill — field editor must match or first focus flashes system white.
    private(set) var shellFillColor: NSColor = .clear
    weak var coordinator: ChromeFigmaTextField.Coordinator?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        // Fill is SwiftUI shell — keep AppKit clear so scale/opacity never flashes a second pill.
        layer?.backgroundColor = nil
        layer?.cornerRadius = 0

        let cell = OpticallyCenteredTextFieldCell(textCell: "")
        cell.isEditable = true
        cell.isSelectable = true
        cell.isScrollable = true
        cell.wraps = false
        cell.usesSingleLineMode = true
        cell.isBordered = false
        cell.isBezeled = false
        cell.drawsBackground = false
        field.cell = cell

        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.focusRingType = .none
        field.maximumNumberOfLines = 1
        field.lineBreakMode = .byTruncatingTail
        field.refusesFirstResponder = false
        field.placeholderString = nil
        addSubview(field)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        field.frame = bounds
        prepareEditor()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(field)
        prepareEditor()
        super.mouseDown(with: event)
    }

    func apply(
        text: String,
        fontSize: CGFloat,
        textColor: NSColor,
        fillColor: NSColor,
        colorScheme: ColorScheme
    ) {
        field.delegate = coordinator
        shellFillColor = fillColor
        let font = AppFont.nsFont(size: fontSize)
        field.font = font
        field.textColor = textColor
        field.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        field.placeholderString = nil
        field.placeholderAttributedString = nil
        if field.stringValue != text {
            field.stringValue = text
        }
        needsLayout = true
        needsDisplay = true
    }

    func syncFocus(_ focused: Bool) {
        let editorIsFirst = field.currentEditor() != nil
            && window?.firstResponder === field.currentEditor()
        let fieldIsFirst = window?.firstResponder === field
        if focused, !editorIsFirst, !fieldIsFirst {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                _ = self.window?.makeFirstResponder(self.field)
                self.prepareEditor()
            }
        } else if !focused, editorIsFirst || fieldIsFirst {
            window?.makeFirstResponder(nil)
        } else if focused {
            prepareEditor()
        }
    }

    func prepareEditor() {
        guard let editor = field.currentEditor() as? NSTextView else { return }
        // Same fill as the pill — never flash system text-editor white on first focus.
        editor.drawsBackground = true
        editor.backgroundColor = shellFillColor
        editor.enclosingScrollView?.drawsBackground = false
        editor.enclosingScrollView?.backgroundColor = .clear
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.isVerticallyResizable = false
        if let font = field.font {
            editor.font = font
        }
        if let textColor = field.textColor {
            editor.textColor = textColor
        }
    }
}

/// Centers the natural Geist Mono line box in the 40pt shell, then +2pt optical down
/// (caps sit high in the em-box vs Figma’s CSS 14/16 rendering).
private final class OpticallyCenteredTextFieldCell: NSTextFieldCell {
    /// Extra downward shift after geometric center.
    private let opticalNudge: CGFloat = 2

    private func textRect(forBounds rect: NSRect) -> NSRect {
        let font = self.font ?? AppFont.nsFont(size: DesignTokens.searchFieldFontSize)
        let lineHeight = ceil(font.ascender - font.descender)
        let padX = DesignTokens.searchFieldPadding
        let y = floor((rect.height - lineHeight) / 2) + opticalNudge
        return NSRect(
            x: padX,
            y: min(y, rect.height - lineHeight),
            width: max(0, rect.width - padX * 2),
            height: lineHeight
        )
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        textRect(forBounds: rect)
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        textRect(forBounds: rect)
    }

    private func paintEditor(_ textObj: NSText, in controlView: NSView) {
        guard let editor = textObj as? NSTextView else { return }
        let fill = (controlView as? ChromeFigmaTextFieldView)?.shellFillColor ?? .clear
        editor.drawsBackground = true
        editor.backgroundColor = fill
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        paintEditor(textObj, in: controlView)
        super.edit(
            withFrame: textRect(forBounds: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            event: event
        )
        paintEditor(textObj, in: controlView)
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        paintEditor(textObj, in: controlView)
        super.select(
            withFrame: textRect(forBounds: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            start: selStart,
            length: selLength
        )
        paintEditor(textObj, in: controlView)
    }
}
