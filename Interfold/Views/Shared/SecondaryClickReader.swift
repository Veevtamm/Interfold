import AppKit
import SwiftUI

/// Captures right-click / Control-click without stealing primary left clicks from SwiftUI.
/// Uses a local event monitor (hit-testing a background NSView is unreliable under SwiftUI).
struct SecondaryClickReader: NSViewRepresentable {
    var onSecondaryClick: (CGPoint) -> Void

    func makeNSView(context: Context) -> SecondaryClickNSView {
        let view = SecondaryClickNSView()
        view.onSecondaryClick = onSecondaryClick
        return view
    }

    func updateNSView(_ nsView: SecondaryClickNSView, context: Context) {
        nsView.onSecondaryClick = onSecondaryClick
    }

    static func dismantleNSView(_ nsView: SecondaryClickNSView, coordinator: ()) {
        nsView.removeMonitor()
    }

    final class SecondaryClickNSView: NSView {
        var onSecondaryClick: ((CGPoint) -> Void)?
        private var monitor: Any?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            // Zero-hit overlay: left clicks fall through to SwiftUI.
            wantsLayer = true
            layer?.backgroundColor = NSColor.clear.cgColor
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                installMonitor()
            } else {
                removeMonitor()
            }
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            if window != nil {
                installMonitor()
            } else {
                removeMonitor()
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func installMonitor() {
            guard monitor == nil, window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.rightMouseDown, .leftMouseDown]
            ) { [weak self] event in
                guard let self else { return event }
                return self.handle(event)
            }
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard let window, event.window === window else { return event }
            guard !isHiddenOrHasHiddenAncestor, !bounds.isEmpty else { return event }

            let isSecondary: Bool
            switch event.type {
            case .rightMouseDown:
                isSecondary = true
            case .leftMouseDown:
                isSecondary = event.modifierFlags.contains(.control)
            default:
                return event
            }
            guard isSecondary else { return event }

            let local = convert(event.locationInWindow, from: nil)
            guard bounds.contains(local) else { return event }

            onSecondaryClick?(event.locationInWindow)
            return nil
        }
    }
}
