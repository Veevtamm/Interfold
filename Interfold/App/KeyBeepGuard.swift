import AppKit

/// Prevents the system NSBeep when keyDown reaches a window with no key-handling first responder.
///
/// Do **not** steal first responder on every mouse click — that races SwiftUI `Button` hit-testing
/// (chrome chips stop responding after a background click). Gallery/Viewer already swallow
/// unused keys via local monitors; the sink is only a fallback when nothing else is focused.
enum KeyBeepGuard {
    private static let sinkID = NSUserInterfaceItemIdentifier("interfold.key-sink")

    /// Keeps a silent first-responder sink in the window so leftover keyDown never hits NSWindow → NSBeep.
    static func attach(to window: NSWindow) {
        let sink: KeySinkView
        if let existing = window.contentView?.subviews.first(where: { $0.identifier == sinkID }) as? KeySinkView {
            sink = existing
        } else {
            let view = KeySinkView(frame: .zero)
            view.identifier = sinkID
            view.autoresizingMask = []
            window.contentView?.addSubview(view)
            sink = view
        }

        let first = window.firstResponder
        let editing =
            first is NSTextView
            || first is NSTextField
            || first is NSSecureTextField
            || first is NSText
        // Only claim when idle / already our sink — never yank focus after a chrome click.
        if !editing, first == nil || first === window || first === sink {
            if first !== sink {
                window.makeFirstResponder(sink)
            }
        }
    }
}

/// Accepts first responder and ignores keys (no beep). Invisible to hit-testing.
private final class KeySinkView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func keyDown(with event: NSEvent) {
        // Intentionally empty — absorbs unused keys.
    }
}
