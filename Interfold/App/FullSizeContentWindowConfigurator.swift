import AppKit
import SwiftUI

/// NSView that never participates in hit-testing (for lifecycle-only representables).
/// Empty AppKit views behind SwiftUI otherwise swallow clicks and trigger NSBeep
/// when `isMovableByWindowBackground` is on.
final class HitThroughNSView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Makes content draw under the traffic-lights band.
/// Figma First open (`4589:5442`): Window Controls at leading 12, top 24.
struct FullSizeContentWindowConfigurator: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> NSView {
        let view = HitThroughNSView()
        DispatchQueue.main.async {
            Self.configure(view.window, coordinator: context.coordinator, isFullScreen: $isFullScreen)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            Self.configure(nsView.window, coordinator: context.coordinator, isFullScreen: $isFullScreen)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var observedWindow: NSWindow?
        var resizeObserver: NSObjectProtocol?
        var moveObserver: NSObjectProtocol?
        var enterFullScreenObserver: NSObjectProtocol?
        var exitFullScreenObserver: NSObjectProtocol?

        deinit {
            tearDown()
        }

        func tearDown() {
            let center = NotificationCenter.default
            if let resizeObserver { center.removeObserver(resizeObserver) }
            if let moveObserver { center.removeObserver(moveObserver) }
            if let enterFullScreenObserver { center.removeObserver(enterFullScreenObserver) }
            if let exitFullScreenObserver { center.removeObserver(exitFullScreenObserver) }
            resizeObserver = nil
            moveObserver = nil
            enterFullScreenObserver = nil
            exitFullScreenObserver = nil
            observedWindow = nil
        }
    }

    private static func configure(
        _ window: NSWindow?,
        coordinator: Coordinator,
        isFullScreen: Binding<Bool>
    ) {
        guard let window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        // Background-move + transparent titlebar easily NSBeeps on “empty” clicks.
        // Drag via titlebar surface only.
        window.isMovableByWindowBackground = false
        window.toolbar = nil
        window.titlebarSeparatorStyle = .none
        window.isOpaque = true

        layoutTrafficLights(in: window)
        installTitlebarDragSurface(in: window)
        KeyBeepGuard.attach(to: window)
        syncFullScreenFlag(window, isFullScreen: isFullScreen)

        if coordinator.observedWindow !== window {
            coordinator.tearDown()
            coordinator.observedWindow = window
            let center = NotificationCenter.default
            coordinator.resizeObserver = center.addObserver(
                forName: NSWindow.didResizeNotification,
                object: window,
                queue: .main
            ) { [weak window] _ in
                guard let window else { return }
                layoutTrafficLights(in: window)
                installTitlebarDragSurface(in: window)
                syncFullScreenFlag(window, isFullScreen: isFullScreen)
            }
            coordinator.moveObserver = center.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: window,
                queue: .main
            ) { [weak window] _ in
                guard let window else { return }
                layoutTrafficLights(in: window)
                installTitlebarDragSurface(in: window)
                KeyBeepGuard.attach(to: window)
                syncFullScreenFlag(window, isFullScreen: isFullScreen)
            }
            coordinator.enterFullScreenObserver = center.addObserver(
                forName: NSWindow.didEnterFullScreenNotification,
                object: window,
                queue: .main
            ) { [weak window] _ in
                guard let window else { return }
                syncFullScreenFlag(window, isFullScreen: isFullScreen)
                layoutTrafficLights(in: window)
            }
            coordinator.exitFullScreenObserver = center.addObserver(
                forName: NSWindow.didExitFullScreenNotification,
                object: window,
                queue: .main
            ) { [weak window] _ in
                guard let window else { return }
                syncFullScreenFlag(window, isFullScreen: isFullScreen)
                layoutTrafficLights(in: window)
                installTitlebarDragSurface(in: window)
            }
        }
    }

    private static func syncFullScreenFlag(_ window: NSWindow, isFullScreen: Binding<Bool>) {
        let full = window.styleMask.contains(.fullScreen)
        if isFullScreen.wrappedValue != full {
            isFullScreen.wrappedValue = full
        }
    }

    /// Transparent titlebar clicks otherwise hit a non-movable view → system beep.
    private static let titlebarDragID = NSUserInterfaceItemIdentifier("interfold.titlebar-drag")

    private static func installTitlebarDragSurface(in window: NSWindow) {
        guard let close = window.standardWindowButton(.closeButton),
              let zoom = window.standardWindowButton(.zoomButton),
              let titleBar = close.superview
        else { return }

        titleBar.subviews
            .filter { $0.identifier == titlebarDragID }
            .forEach { $0.removeFromSuperview() }

        // Fullscreen titlebar is transient (menu-bar hover) — no drag surface.
        guard !window.styleMask.contains(.fullScreen) else { return }

        // Thin strip ABOVE chrome chips (chromeTopInset = 12). A full-height surface
        // sits on top of Path / Back / Search and eats their clicks.
        let gap: CGFloat = 8
        let originX = zoom.frame.maxX + gap
        let stripHeight = DesignTokens.chromeTopInset
        let dragFrame = NSRect(
            x: originX,
            y: titleBar.bounds.height - stripHeight,
            width: max(titleBar.bounds.width - originX, 0),
            height: stripHeight
        )
        let drag = TitlebarDragSurfaceView(frame: dragFrame)
        drag.identifier = titlebarDragID
        // Stick to the top edge; do not stretch to full titlebar height.
        drag.autoresizingMask = [.width, .minYMargin]
        titleBar.addSubview(drag, positioned: .below, relativeTo: close)
    }

    private static func layoutTrafficLights(in window: NSWindow) {
        guard let close = window.standardWindowButton(.closeButton),
              let miniaturize = window.standardWindowButton(.miniaturizeButton),
              let zoom = window.standardWindowButton(.zoomButton),
              let container = close.superview
        else { return }

        let size = close.frame.size
        // Keep system spacing between the three buttons.
        let gap = max(miniaturize.frame.minX - close.frame.maxX, 6)

        let leading: CGFloat
        let y: CGFloat
        if window.styleMask.contains(.fullScreen) {
            // Menu-bar reveal strip: center lights vertically (system-like).
            // Windowed Figma offset (top 24) must not apply here — it pushes them out of the bar.
            leading = DesignTokens.trafficLightsLeading
            y = max((container.bounds.height - size.height) / 2, 0)
        } else {
            // Figma First open: leading 12, top 24.
            leading = DesignTokens.trafficLightsLeading
            let top = DesignTokens.trafficLightsTop
            // Titlebar container: y grows upward from its bottom edge.
            y = container.bounds.height - top - size.height
        }

        close.setFrameOrigin(NSPoint(x: leading, y: y))
        miniaturize.setFrameOrigin(NSPoint(x: leading + size.width + gap, y: y))
        zoom.setFrameOrigin(NSPoint(x: leading + 2 * (size.width + gap), y: y))
    }
}

/// Thin top strip: drag window without covering SwiftUI chrome under fullSizeContentView.
private final class TitlebarDragSurfaceView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}
