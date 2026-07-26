import AppKit
import SwiftUI

/// AppKit / SwiftUI cursor for chrome — plain `Button` stays an arrow unless we set one.
enum ChromeCursorKind {
    case pointingHand
    case iBeam
    case resizeLeftRight

    var nsCursor: NSCursor {
        switch self {
        case .pointingHand: return .pointingHand
        case .iBeam: return .iBeam
        case .resizeLeftRight: return .resizeLeftRight
        }
    }

    @available(macOS 15.0, *)
    var pointerStyle: PointerStyle {
        switch self {
        case .pointingHand: return .link
        case .iBeam: return .horizontalText
        case .resizeLeftRight: return .columnResize
        }
    }
}

/// Fallback for macOS 14: disable window cursor rects so SwiftUI redraws don't wipe `NSCursor`.
enum ChromeCursorGate {
    private static var depth = 0

    static func begin(_ cursor: NSCursor) {
        if depth == 0 {
            for window in NSApp.windows {
                window.disableCursorRects()
            }
        }
        depth += 1
        cursor.set()
    }

    static func end() {
        guard depth > 0 else { return }
        depth -= 1
        if depth == 0 {
            for window in NSApp.windows {
                window.enableCursorRects()
            }
            NSCursor.arrow.set()
        }
    }
}

private struct ChromeCursorModifier: ViewModifier {
    let kind: ChromeCursorKind
    var isEnabled: Bool = true
    @State private var isActive = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                DispatchQueue.main.async {
                    setActive(hovering && isEnabled)
                }
            }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    DispatchQueue.main.async { setActive(false) }
                }
            }
            .onDisappear {
                setActive(false)
            }
    }

    private func setActive(_ active: Bool) {
        if active == isActive { return }
        if active {
            ChromeCursorGate.begin(kind.nsCursor)
            isActive = true
        } else {
            ChromeCursorGate.end()
            isActive = false
        }
    }
}

extension View {
    /// Pointing hand / I-beam / resize. Prefers SwiftUI `pointerStyle` (macOS 15+).
    @ViewBuilder
    func chromeCursor(_ kind: ChromeCursorKind, enabled: Bool = true) -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(enabled ? kind.pointerStyle : nil)
        } else {
            modifier(ChromeCursorModifier(kind: kind, isEnabled: enabled))
        }
    }
}

struct ChromePressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(pressScale(isPressed: configuration.isPressed))
            .animation(
                DesignTokens.uiEaseOut(
                    duration: DesignTokens.chromePressDuration,
                    reduceMotion: reduceMotion
                ),
                value: configuration.isPressed
            )
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed {
                    UISoundPlayer.playPress()
                }
            }
            // Native pointer on the label — every chrome `Button` using this style.
            .chromeCursor(.pointingHand)
    }

    private func pressScale(isPressed: Bool) -> CGFloat {
        if reduceMotion { return 1 }
        return isPressed ? DesignTokens.chromePressScale : 1
    }
}

struct ChromeButton: View {
    @Environment(\.appTheme) private var theme

    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.text)
                .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                .padding(DesignTokens.chromePadding)
                .background(theme.chromeFill)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeCorner, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .onHover { hovering in
            if hovering {
                UISoundPlayer.playHover()
            }
        }
    }
}

struct FilenameChip: View {
    @Environment(\.appTheme) private var theme

    let fileName: String

    var body: some View {
        Text(fileName)
            .appFont(DesignTokens.pathFontSize)
            .foregroundStyle(theme.text)
            .lineLimit(1)
            .frame(height: DesignTokens.iconSize) // 16 — same as chrome icon / Figma leading
            .padding(DesignTokens.chromePadding)
            .background(theme.chromeFill)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeCorner, style: .continuous))
    }
}

/// Figma Counter (`50:474`): Geist Mono 12/12 in a 16pt row, optical top inset 3.
struct ChromeCounter: View {
    @Environment(\.appTheme) private var theme

    let value: Int
    /// Hover (and not selected): Light Plus Darker / Dark Plus Lighter.
    var usesBlend: Bool = false

    var body: some View {
        Text("\(value)")
            .appFont(DesignTokens.pathCounterFontSize)
            .foregroundStyle(theme.chromeMuted)
            .frame(height: DesignTokens.pathCounterLeading, alignment: .center)
            .padding(.top, DesignTokens.pathCounterOpticalTop)
            .padding(.bottom, DesignTokens.pathCounterOpticalBottom)
            .fixedSize(horizontal: true, vertical: true)
            .compositingGroup()
            .blendMode(theme.chromeMutedHoverBlend(active: usesBlend))
    }
}

/// Figma chrome chip 40×40 (shell 8 / inset 2 / inner pad 10). Hover inner = `chromeQuietFill`.
/// `isSelected` — open panel state (selected fill + selected text).
/// `selectedHoverSystemName` — when selected + hovered (e.g. gear → xmark via blur + opacity).
/// Base `systemName` changes use the same blur + opacity crossfade (e.g. plus → link).
/// `hoverResetToken` — bump when layout/siblings move under the cursor (e.g. Path morph)
/// so a missed `onHover(false)` cannot leave the quiet fill stuck.
/// `isEnabled` — false = muted icon (`chromeMuted`), no hover / press / hit.
struct ChromeShellButton: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    /// Settled base glyph (may lag `systemName` during crossfade).
    @State private var displayedSystemName: String = ""
    /// Incoming base glyph while crossfading from `displayedSystemName`.
    @State private var incomingSystemName: String?
    @State private var showIncomingSystemName = false

    let systemName: String
    var iconPointSize: CGFloat = 16
    var isSelected: Bool = false
    var isEnabled: Bool = true
    var selectedHoverSystemName: String? = nil
    var hoverResetToken: AnyHashable? = nil
    let action: () -> Void

    private var showSelectedHoverIcon: Bool {
        isEnabled && isSelected && isHovered && selectedHoverSystemName != nil
    }

    private var settledSystemName: String {
        displayedSystemName.isEmpty ? systemName : displayedSystemName
    }

    private var innerFill: Color {
        guard isEnabled else { return Color.clear }
        return theme.chromeInteractiveFill(isSelected: isSelected, isHovered: isHovered)
    }

    private var iconColor: Color {
        if !isEnabled { return theme.chromeMuted }
        return isSelected ? theme.chromeSelectedText : theme.text
    }

    private var iconSwapAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.chromeIconSwapDuration,
            reduceMotion: reduceMotion
        )
    }

    var body: some View {
        Button {
            guard isEnabled else { return }
            // Clear before navigation/layout change — `onHover(false)` often never fires.
            clearHover(animated: false)
            action()
        } label: {
            iconLabel
                .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                .padding(DesignTokens.chromeInnerPadding)
                .background(innerFill)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
                .padding(DesignTokens.chromeShellPadding)
                .background(theme.chromeFill)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .allowsHitTesting(isEnabled)
        .chromeCursor(.pointingHand, enabled: isEnabled)
        .onAppear {
            if displayedSystemName.isEmpty {
                displayedSystemName = systemName
            }
        }
        .onChange(of: systemName) { _, newName in
            animateBaseSystemName(to: newName)
        }
        .onHover { hovering in
            guard isEnabled else { return }
            if hovering {
                UISoundPlayer.playHover()
            }
            withAnimation(iconSwapAnimation) {
                isHovered = hovering
            }
        }
        .onDisappear {
            clearHover(animated: false)
        }
        .onChange(of: hoverResetToken) { _, _ in
            clearHover(animated: true)
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled {
                clearHover(animated: false)
            }
        }
    }

    private func clearHover(animated: Bool) {
        guard isHovered else { return }
        if animated {
            withAnimation(iconSwapAnimation) {
                isHovered = false
            }
        } else {
            isHovered = false
        }
    }

    private func animateBaseSystemName(to newName: String) {
        if displayedSystemName.isEmpty {
            displayedSystemName = newName
            return
        }
        guard newName != displayedSystemName else {
            incomingSystemName = nil
            showIncomingSystemName = false
            return
        }
        if reduceMotion {
            displayedSystemName = newName
            incomingSystemName = nil
            showIncomingSystemName = false
            return
        }
        incomingSystemName = newName
        showIncomingSystemName = false
        withAnimation(iconSwapAnimation) {
            showIncomingSystemName = true
        }
        let token = newName
        DispatchQueue.main.asyncAfter(deadline: .now() + DesignTokens.chromeIconSwapDuration) {
            guard incomingSystemName == token else { return }
            displayedSystemName = token
            incomingSystemName = nil
            showIncomingSystemName = false
        }
    }

    @ViewBuilder
    private var iconLabel: some View {
        ZStack {
            iconImage(settledSystemName)
                .opacity(baseIconOpacity(isIncoming: false))
                .blur(radius: baseIconBlur(isIncoming: false))

            if let incomingSystemName {
                iconImage(incomingSystemName)
                    .opacity(baseIconOpacity(isIncoming: true))
                    .blur(radius: baseIconBlur(isIncoming: true))
            }

            if let selectedHoverSystemName {
                iconImage(selectedHoverSystemName)
                    .opacity(showSelectedHoverIcon ? 1 : 0)
                    .blur(radius: hoverIconBlur)
            }
        }
    }

    private func baseIconOpacity(isIncoming: Bool) -> Double {
        if showSelectedHoverIcon { return 0 }
        if incomingSystemName != nil {
            return (isIncoming == showIncomingSystemName) ? 1 : 0
        }
        return isIncoming ? 0 : 1
    }

    /// Crossfade: outgoing blurs out, incoming sharpens in. Off when Reduce Motion.
    private func baseIconBlur(isIncoming: Bool) -> CGFloat {
        if reduceMotion { return 0 }
        if showSelectedHoverIcon { return 5 }
        if incomingSystemName != nil {
            let active = isIncoming == showIncomingSystemName
            return active ? 0 : 5
        }
        return 0
    }

    private var hoverIconBlur: CGFloat {
        if reduceMotion { return 0 }
        return showSelectedHoverIcon ? 0 : 5
    }

    private func iconImage(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: iconPointSize, weight: .medium))
            .foregroundStyle(iconColor)
            .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
    }
}
