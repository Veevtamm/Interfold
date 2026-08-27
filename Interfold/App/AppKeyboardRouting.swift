import AppKit
import SwiftUI

/// Shared keyboard / anti-beep helpers. Gallery and Viewer monitors live here.
/// Letter shortcuts use ANSI key codes so they work on Russian (and other) layouts.
enum AppKeyboardRouting {
    static let keyEscape: UInt16 = 53
    static let keyTab: UInt16 = 48
    static let keySpace: UInt16 = 49
    static let keyLeft: UInt16 = 123
    static let keyRight: UInt16 = 124

    // ANSI letter / digit key codes (physical keys — layout-independent).
    static let keyA: UInt16 = 0
    static let keyS: UInt16 = 1
    static let keyD: UInt16 = 2
    static let keyF: UInt16 = 3
    static let keyH: UInt16 = 4
    static let keyG: UInt16 = 5
    static let keyZ: UInt16 = 6
    static let keyC: UInt16 = 8
    static let keyV: UInt16 = 9
    /// ISO § key (left of 1 / `kVK_ISO_Section`). Layout-independent physical key.
    static let keySection: UInt16 = 10
    static let keyR: UInt16 = 15
    static let keyT: UInt16 = 17
    static let key1: UInt16 = 18
    static let key2: UInt16 = 19
    static let key3: UInt16 = 20
    static let key4: UInt16 = 21
    static let keyEquals: UInt16 = 24
    static let keyMinus: UInt16 = 27

    /// True when a text field owns first responder (let typing through).
    static func isEditingText(in window: NSWindow?) -> Bool {
        guard let first = window?.firstResponder else { return false }
        return first is NSTextView
            || first is NSTextField
            || first is NSSecureTextField
            || first is NSText
    }

    static func hasCommandOptionOrControl(_ event: NSEvent) -> Bool {
        event.modifierFlags.contains(.command)
            || event.modifierFlags.contains(.option)
            || event.modifierFlags.contains(.control)
    }
}

// MARK: - Gallery chrome shortcuts

/// Gallery shortcut handlers — one bag instead of 15+ optional closures.
struct GalleryKeyActions {
    var onEscape: () -> Void
    var onToggleAutoplay: () -> Void
    var onToggleChrome: () -> Void
    var onToggleTheme: () -> Void
    var onToggleSounds: () -> Void
    var onToggleSearch: () -> Void
    var onToggleGallerySettings: () -> Void
    var onToggleSortOrder: () -> Void
    var onPasteClipboard: () -> Void
    var onSortFolders: () -> Void
    var onSortName: () -> Void
    var onSortDate: () -> Void
    var onSortType: () -> Void
    var onSortRandom: () -> Void
    var onColumnsDecrease: () -> Void
    var onColumnsIncrease: () -> Void
}

/// Local key monitor for gallery chrome shortcuts (A / § / T / S / F / G / R random, Tab Order, ⌘V paste, sort 1–4, columns, Escape).
struct GalleryKeyboardMonitor: NSViewRepresentable {
    /// First open has no folder — skip Add / Search / Grid / sort shortcuts.
    var hasOpenFolder: Bool
    var isAnyPanelOpen: Bool
    /// Search / link field expects typing — don't steal letter shortcuts.
    var isChromeTextInputActive: Bool
    /// False while Viewer is open (gallery stays mounted underneath).
    var isActive: Bool = true
    var actions: GalleryKeyActions

    func makeNSView(context: Context) -> NSView {
        context.coordinator.sync(from: self)
        context.coordinator.install()
        return HitThroughNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.sync(from: self)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.remove()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        nonisolated(unsafe) private var hasOpenFolder = false
        nonisolated(unsafe) private var isAnyPanelOpen = false
        nonisolated(unsafe) private var isChromeTextInputActive = false
        nonisolated(unsafe) private var isActive = true
        nonisolated(unsafe) private var actions: GalleryKeyActions?
        private var monitor: Any?

        func sync(from source: GalleryKeyboardMonitor) {
            hasOpenFolder = source.hasOpenFolder
            isAnyPanelOpen = source.isAnyPanelOpen
            isChromeTextInputActive = source.isChromeTextInputActive
            isActive = source.isActive
            actions = source.actions
        }

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return nil }
                return self.handle(event)
            }
        }

        func remove() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            remove()
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard isActive, let actions else { return event }

            if event.keyCode == AppKeyboardRouting.keyEscape {
                if isAnyPanelOpen {
                    invoke(actions.onEscape)
                }
                return nil
            }

            // Let Cmd+V / typing through when a text field is focused (e.g. search / link).
            if AppKeyboardRouting.isEditingText(in: event.window) || isChromeTextInputActive {
                return event
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let hasCommand = flags.contains(.command)
            let hasOptionOrControl = flags.contains(.option) || flags.contains(.control)

            if hasCommand, !hasOptionOrControl {
                if event.keyCode == AppKeyboardRouting.keyV {
                    guard hasOpenFolder else { return event }
                    invoke(actions.onPasteClipboard)
                    return nil
                }
                return event
            }

            if AppKeyboardRouting.hasCommandOptionOrControl(event) {
                return event
            }

            if event.keyCode == AppKeyboardRouting.keyTab {
                guard hasOpenFolder else { return nil }
                invoke(actions.onToggleSortOrder)
                return nil
            }

            let action: (() -> Void)?
            switch event.keyCode {
            case AppKeyboardRouting.keyA: action = actions.onToggleAutoplay
            case AppKeyboardRouting.keySection: action = actions.onToggleChrome
            case AppKeyboardRouting.keyT: action = actions.onToggleTheme
            case AppKeyboardRouting.keyS: action = actions.onToggleSounds
            case AppKeyboardRouting.keyF:
                guard hasOpenFolder else { return nil }
                action = actions.onToggleSearch
            case AppKeyboardRouting.keyG:
                guard hasOpenFolder else { return nil }
                action = actions.onToggleGallerySettings
            case AppKeyboardRouting.keyR:
                guard hasOpenFolder else { return nil }
                action = actions.onSortRandom
            case AppKeyboardRouting.key1:
                guard hasOpenFolder else { return nil }
                action = actions.onSortFolders
            case AppKeyboardRouting.key2:
                guard hasOpenFolder else { return nil }
                action = actions.onSortName
            case AppKeyboardRouting.key3:
                guard hasOpenFolder else { return nil }
                action = actions.onSortDate
            case AppKeyboardRouting.key4:
                guard hasOpenFolder else { return nil }
                action = actions.onSortType
            case AppKeyboardRouting.keyMinus:
                guard hasOpenFolder else { return nil }
                action = actions.onColumnsDecrease
            case AppKeyboardRouting.keyEquals:
                guard hasOpenFolder else { return nil }
                action = actions.onColumnsIncrease
            default:
                return nil
            }
            invoke(action)
            return nil
        }

        /// Hover feedback on every handled shortcut key (while sounds are on).
        private func invoke(_ action: (() -> Void)?) {
            Task { @MainActor in
                UISoundPlayer.playHover()
                action?()
            }
        }
    }
}

// MARK: - Viewer input

/// App-local key/scroll monitors for Viewer. Installed on appear, removed on disappear.
enum ViewerInputBinding {
    private static var scrollMonitor: Any?
    private static var keyMonitor: Any?
    private static var accumulated: CGFloat = 0
    private static var lastNavigation = Date.distantPast

    private static var onNavigate: ((Int) -> Bool)?
    private static var onClose: (() -> Void)?
    private static var onOriginalSize: (() -> Void)?
    private static var onRevealInFinder: (() -> Void)?
    private static var onSearchInInternet: (() -> Void)?
    private static var onCopyMedia: (() -> Void)?
    private static var onToggleImageDithering: (() -> Void)?
    private static var onToggleHalftoneDots: (() -> Void)?
    /// Space play/pause for GIF / video. Return true if handled.
    private static var onTogglePlayback: (() -> Bool)?
    /// Scroll zoom while original-size canvas is active. Return true if handled.
    private static var onOriginalScrollZoom: ((CGFloat) -> Bool)?

    private static let threshold: CGFloat = 8
    private static let cooldown: TimeInterval = 0.22

    static func activate(
        onNavigate: @escaping (Int) -> Bool,
        onClose: @escaping () -> Void,
        onOriginalSize: @escaping () -> Void,
        onRevealInFinder: @escaping () -> Void,
        onSearchInInternet: @escaping () -> Void,
        onCopyMedia: @escaping () -> Void,
        onToggleImageDithering: @escaping () -> Void,
        onToggleHalftoneDots: @escaping () -> Void,
        onTogglePlayback: @escaping () -> Bool,
        onOriginalScrollZoom: @escaping (CGFloat) -> Bool
    ) {
        self.onNavigate = onNavigate
        self.onClose = onClose
        self.onOriginalSize = onOriginalSize
        self.onRevealInFinder = onRevealInFinder
        self.onSearchInInternet = onSearchInInternet
        self.onCopyMedia = onCopyMedia
        self.onToggleImageDithering = onToggleImageDithering
        self.onToggleHalftoneDots = onToggleHalftoneDots
        self.onTogglePlayback = onTogglePlayback
        self.onOriginalScrollZoom = onOriginalScrollZoom
        installIfNeeded()
    }

    static func deactivate() {
        removeMonitors()
        onNavigate = nil
        onClose = nil
        onOriginalSize = nil
        onRevealInFinder = nil
        onSearchInInternet = nil
        onCopyMedia = nil
        onToggleImageDithering = nil
        onToggleHalftoneDots = nil
        onTogglePlayback = nil
        onOriginalScrollZoom = nil
        accumulated = 0
    }

    private static func installIfNeeded() {
        if scrollMonitor == nil {
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                if handleScroll(event) {
                    return nil
                }
                return event
            }
        }
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                handleKey(event)
            }
        }
    }

    private static func removeMonitors() {
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    /// Returns true when the event was consumed (original-size zoom).
    @discardableResult
    private static func handleScroll(_ event: NSEvent) -> Bool {
        var dx = event.scrollingDeltaX
        var dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas {
            dx *= 20
            dy *= 20
        }

        let delta = abs(dy) >= abs(dx) ? dy : dx
        guard abs(delta) > 0.01 else { return false }

        // Original-size mode: plain scroll zooms (no ⌘). Skip neighbor navigation.
        if onOriginalScrollZoom?(delta) == true {
            accumulated = 0
            return true
        }

        accumulated += delta

        guard Date().timeIntervalSince(lastNavigation) >= cooldown else { return false }

        if accumulated >= threshold {
            navigate(+1)
        } else if accumulated <= -threshold {
            navigate(-1)
        }
        return false
    }

    private static func handleKey(_ event: NSEvent) -> NSEvent? {
        if AppKeyboardRouting.isEditingText(in: NSApp.keyWindow) {
            return event
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasCommand = flags.contains(.command)
        let hasOptionOrControl = flags.contains(.option) || flags.contains(.control)

        if hasCommand, !hasOptionOrControl {
            // Figma viewer options: Copy keeps ⌘ (⌘C). Effects: ⌘D / ⌘H.
            // Reveal / Lens are plain F / G.
            switch event.keyCode {
            case AppKeyboardRouting.keyC:
                invoke(onCopyMedia)
                return nil
            case AppKeyboardRouting.keyD:
                invoke(onToggleImageDithering)
                return nil
            case AppKeyboardRouting.keyH:
                invoke(onToggleHalftoneDots)
                return nil
            default:
                return event
            }
        }

        if AppKeyboardRouting.hasCommandOptionOrControl(event) {
            return event
        }

        switch event.keyCode {
        case AppKeyboardRouting.keyEscape:
            invoke(onClose)
            return nil
        case AppKeyboardRouting.keyLeft:
            navigate(-1, playSoundAlways: true)
            return nil
        case AppKeyboardRouting.keyRight:
            navigate(+1, playSoundAlways: true)
            return nil
        case AppKeyboardRouting.keyZ:
            invoke(onOriginalSize)
            return nil
        case AppKeyboardRouting.keyF:
            invoke(onRevealInFinder)
            return nil
        case AppKeyboardRouting.keyG:
            invoke(onSearchInInternet)
            return nil
        case AppKeyboardRouting.keySpace:
            invokeHandled(onTogglePlayback)
            return nil
        default:
            return nil
        }
    }

    /// Hover feedback on every handled shortcut key (while sounds are on).
    private static func invoke(_ action: (() -> Void)?) {
        let run = {
            UISoundPlayer.playHover()
            action?()
        }
        if Thread.isMainThread {
            run()
        } else {
            DispatchQueue.main.async(execute: run)
        }
    }

    /// Hover only when the action reports it handled the key (e.g. Space on GIF/video).
    private static func invokeHandled(_ action: (() -> Bool)?) {
        let run = {
            if action?() == true {
                UISoundPlayer.playHover()
            }
        }
        if Thread.isMainThread {
            run()
        } else {
            DispatchQueue.main.async(execute: run)
        }
    }

    /// - Parameter playSoundAlways: keyboard ←/→ always feedback; scroll only when media changes.
    private static func navigate(_ direction: Int, playSoundAlways: Bool = false) {
        accumulated = 0
        lastNavigation = Date()
        let action = onNavigate
        let run = {
            let changed = action?(direction) ?? false
            if playSoundAlways || changed {
                UISoundPlayer.playHover()
            }
        }
        if Thread.isMainThread {
            run()
        } else {
            DispatchQueue.main.async(execute: run)
        }
    }
}

private struct ViewerInputLifecycle: ViewModifier {
    /// Bumped by Viewer when scroll/key handler inputs change (avoids stale closures).
    var handlerEpoch: UInt64
    var onNavigate: (Int) -> Bool
    var onClose: () -> Void
    var onOriginalSize: () -> Void
    var onRevealInFinder: () -> Void
    var onSearchInInternet: () -> Void
    var onCopyMedia: () -> Void
    var onToggleImageDithering: () -> Void
    var onToggleHalftoneDots: () -> Void
    var onTogglePlayback: () -> Bool
    var onOriginalScrollZoom: (CGFloat) -> Bool

    func body(content: Content) -> some View {
        content.background(
            ViewerInputMonitorHost(
                handlerEpoch: handlerEpoch,
                onNavigate: onNavigate,
                onClose: onClose,
                onOriginalSize: onOriginalSize,
                onRevealInFinder: onRevealInFinder,
                onSearchInInternet: onSearchInInternet,
                onCopyMedia: onCopyMedia,
                onToggleImageDithering: onToggleImageDithering,
                onToggleHalftoneDots: onToggleHalftoneDots,
                onTogglePlayback: onTogglePlayback,
                onOriginalScrollZoom: onOriginalScrollZoom
            )
        )
    }
}

/// Installs Viewer key/scroll monitors in `makeNSView` so the first Space isn't dropped
/// while `onAppear` is still pending.
private struct ViewerInputMonitorHost: NSViewRepresentable {
    var handlerEpoch: UInt64
    var onNavigate: (Int) -> Bool
    var onClose: () -> Void
    var onOriginalSize: () -> Void
    var onRevealInFinder: () -> Void
    var onSearchInInternet: () -> Void
    var onCopyMedia: () -> Void
    var onToggleImageDithering: () -> Void
    var onToggleHalftoneDots: () -> Void
    var onTogglePlayback: () -> Bool
    var onOriginalScrollZoom: (CGFloat) -> Bool

    func makeNSView(context: Context) -> NSView {
        context.coordinator.apply(self)
        return HitThroughNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.apply(self)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        ViewerInputBinding.deactivate()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        private var lastEpoch: UInt64?

        func apply(_ source: ViewerInputMonitorHost) {
            guard lastEpoch != source.handlerEpoch else { return }
            lastEpoch = source.handlerEpoch
            ViewerInputBinding.activate(
                onNavigate: source.onNavigate,
                onClose: source.onClose,
                onOriginalSize: source.onOriginalSize,
                onRevealInFinder: source.onRevealInFinder,
                onSearchInInternet: source.onSearchInInternet,
                onCopyMedia: source.onCopyMedia,
                onToggleImageDithering: source.onToggleImageDithering,
                onToggleHalftoneDots: source.onToggleHalftoneDots,
                onTogglePlayback: source.onTogglePlayback,
                onOriginalScrollZoom: source.onOriginalScrollZoom
            )
        }
    }
}

extension View {
    func viewerInputMonitors(
        handlerEpoch: UInt64,
        onNavigate: @escaping (Int) -> Bool,
        onClose: @escaping () -> Void,
        onOriginalSize: @escaping () -> Void = {},
        onRevealInFinder: @escaping () -> Void = {},
        onSearchInInternet: @escaping () -> Void = {},
        onCopyMedia: @escaping () -> Void = {},
        onToggleImageDithering: @escaping () -> Void = {},
        onToggleHalftoneDots: @escaping () -> Void = {},
        onTogglePlayback: @escaping () -> Bool = { false },
        onOriginalScrollZoom: @escaping (CGFloat) -> Bool = { _ in false }
    ) -> some View {
        modifier(
            ViewerInputLifecycle(
                handlerEpoch: handlerEpoch,
                onNavigate: onNavigate,
                onClose: onClose,
                onOriginalSize: onOriginalSize,
                onRevealInFinder: onRevealInFinder,
                onSearchInInternet: onSearchInInternet,
                onCopyMedia: onCopyMedia,
                onToggleImageDithering: onToggleImageDithering,
                onToggleHalftoneDots: onToggleHalftoneDots,
                onTogglePlayback: onTogglePlayback,
                onOriginalScrollZoom: onOriginalScrollZoom
            )
        )
    }
}
