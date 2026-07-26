import AppKit
import SwiftUI

/// Reports its window-space bounds for Path hover close checks (morph-safe).
enum PathHoverTargetBounds {
    static var windowRect: CGRect?
}

/// Zero-hit view that publishes its window bounds whenever Path chip/menu layout changes.
struct PathHoverBoundsReader: NSViewRepresentable {
    func makeNSView(context: Context) -> BoundsNSView {
        BoundsNSView()
    }

    func updateNSView(_ nsView: BoundsNSView, context: Context) {
        nsView.publishBounds()
    }

    final class BoundsNSView: NSView {
        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.backgroundColor = NSColor.clear.cgColor
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            publishBounds()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            publishBounds()
        }

        func publishBounds() {
            guard window != nil, !bounds.isEmpty else { return }
            PathHoverTargetBounds.windowRect = convert(bounds, to: nil)
        }
    }
}

/// Dismisses when the pointer leaves the host view bounds expanded by horizontal/vertical slop.
/// Does not steal hits — listens via a local `mouseMoved` monitor.
struct HoverSlopDismissTracker: NSViewRepresentable {
    var slopX: CGFloat
    var slopY: CGFloat
    var onDismiss: () -> Void

    init(slop: CGFloat, onDismiss: @escaping () -> Void) {
        self.slopX = slop
        self.slopY = slop
        self.onDismiss = onDismiss
    }

    init(slopX: CGFloat, slopY: CGFloat, onDismiss: @escaping () -> Void) {
        self.slopX = slopX
        self.slopY = slopY
        self.onDismiss = onDismiss
    }

    func makeNSView(context: Context) -> TrackerNSView {
        let view = TrackerNSView()
        view.slopX = slopX
        view.slopY = slopY
        view.onDismiss = onDismiss
        return view
    }

    func updateNSView(_ nsView: TrackerNSView, context: Context) {
        nsView.slopX = slopX
        nsView.slopY = slopY
        nsView.onDismiss = onDismiss
    }

    static func dismantleNSView(_ nsView: TrackerNSView, coordinator: ()) {
        nsView.removeMonitor()
    }

    final class TrackerNSView: NSView {
        var slopX: CGFloat = 10
        var slopY: CGFloat = 10
        var onDismiss: (() -> Void)?
        private var monitor: Any?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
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
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
                self?.checkPointer()
                return event
            }
        }

        private func checkPointer() {
            guard let window, !isHiddenOrHasHiddenAncestor, !bounds.isEmpty else { return }
            let padded = convert(bounds, to: nil).insetBy(dx: -slopX, dy: -slopY)
            let point = window.mouseLocationOutsideOfEventStream
            guard !padded.contains(point) else { return }
            // One-shot: avoid repeated dismiss while the pointer stays outside.
            let dismiss = onDismiss
            removeMonitor()
            DispatchQueue.main.async {
                dismiss?()
            }
        }
    }
}
