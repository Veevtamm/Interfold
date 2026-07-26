import AppKit
import SwiftUI

/// Path chip morphs into recent-folders menu (same shell). Figma `4606:6206`.
struct PathChromeControl: View {
    @ObservedObject var session: AppSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var closeTask: Task<Void, Never>?
    /// Ignore SwiftUI hover-exit noise while the shell morphs under a still cursor.
    @State private var ignoreExitUntil: Date?

    var body: some View {
        PathFoldersPanel(session: session, isExpanded: session.isPathMenuOpen)
            // Hug chip/menu width, but never past `pathMaxWidth` (truncate long names).
            .frame(maxWidth: DesignTokens.pathMaxWidth, alignment: .leading)
            .fixedSize(horizontal: true, vertical: true)
            .animation(morphAnimation, value: session.isPathMenuOpen)
            .background {
                PathHoverBoundsReader()
                    .allowsHitTesting(false)
            }
            .onHover(perform: handleHover)
            .onDisappear {
                closeTask?.cancel()
                closeTask = nil
                ignoreExitUntil = nil
                PathHoverTargetBounds.windowRect = nil
            }
    }

    private var morphAnimation: Animation? {
        DesignTokens.uiEaseInOut(
            duration: DesignTokens.pathMorphDuration,
            reduceMotion: reduceMotion
        )
    }

    private func handleHover(_ hovering: Bool) {
        closeTask?.cancel()
        closeTask = nil

        if hovering {
            if !session.isPathMenuOpen {
                UISoundPlayer.playHover()
                // Morph churn emits false exits; ignore them until the shell settles.
                ignoreExitUntil = Date().addingTimeInterval(DesignTokens.pathMorphDuration + 0.08)
                session.setPathMenuOpen(true)
                schedulePostMorphPointerCheck()
            }
            return
        }

        if let ignoreExitUntil, Date() < ignoreExitUntil {
            // Layout noise during morph — keep open; post-morph check will verify pointer.
            schedulePostMorphPointerCheck()
            return
        }

        scheduleClose(afterNanoseconds: DesignTokens.pathMenuHoverCloseDelayNanoseconds)
    }

    /// After morph, close only if the cursor is actually outside the chip/menu.
    private func schedulePostMorphPointerCheck() {
        closeTask?.cancel()
        let deadline = ignoreExitUntil ?? Date()
        let delay = max(deadline.timeIntervalSinceNow, 0) + 0.02
        let nanos = UInt64(delay * 1_000_000_000)
        closeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            guard session.isPathMenuOpen else { return }
            guard !isPointerInsidePathTarget() else { return }
            session.setPathMenuOpen(false)
            ignoreExitUntil = nil
        }
    }

    private func scheduleClose(afterNanoseconds nanos: UInt64) {
        closeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            guard session.isPathMenuOpen else { return }
            guard !isPointerInsidePathTarget() else { return }
            session.setPathMenuOpen(false)
            ignoreExitUntil = nil
        }
    }
}

/// Cursor vs Path chip/menu bounds in window space (updated by `PathHoverBoundsReader`).
private func isPointerInsidePathTarget() -> Bool {
    guard let rect = PathHoverTargetBounds.windowRect,
          let window = NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible) else {
        return false
    }
    return rect.contains(window.mouseLocationOutsideOfEventStream)
}

/// Single shell: collapsed Path chip / Select folder, or opened folders list.
struct PathFoldersPanel: View {
    @ObservedObject var session: AppSession
    var isExpanded: Bool
    @Environment(\.appTheme) private var theme

    /// Row width hugs longest folder label (name + counter), then 10pt to ✕.
    private var expandedRowWidth: CGFloat {
        let folderWidths = session.recentFolders.map { record in
            PathMenuLayout.folderRowWidth(name: record.name, count: count(for: record))
        }
        return max(folderWidths.max() ?? 0, PathMenuLayout.selectFolderRowWidth())
    }

    private var expandedMenuWidth: CGFloat {
        min(expandedRowWidth + DesignTokens.chromeShellPadding * 2, DesignTokens.pathMaxWidth)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isExpanded ? DesignTokens.pathMenuRowGap : 0) {
            if isExpanded {
                ForEach(session.recentFolders) { record in
                    PathFolderRow(
                        name: record.name,
                        count: count(for: record),
                        rowWidth: min(expandedRowWidth, DesignTokens.pathMaxInnerWidth),
                        isCurrent: isCurrent(record),
                        onSelect: {
                            if isCurrent(record) {
                                session.setPathMenuOpen(false)
                            } else {
                                session.openRecentFolder(record)
                            }
                        },
                        onRemove: { session.removeRecentFolder(record) }
                    )
                    .transition(.opacity)
                }

                PathSelectFolderRow(rowWidth: min(expandedRowWidth, DesignTokens.pathMaxInnerWidth)) {
                    session.openFolder()
                }
                .transition(.opacity)
            } else if session.folderURL != nil {
                PathCollapsedChip(
                    folderName: session.folderName,
                    count: session.visibleItems.count
                )
            } else {
                PathCollapsedFolderButton {
                    session.openFolder()
                }
            }
        }
        .padding(DesignTokens.chromeShellPadding)
        .frame(
            width: isExpanded ? expandedMenuWidth : nil,
            alignment: .leading
        )
        .frame(maxWidth: DesignTokens.pathMaxWidth, alignment: .leading)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
    }

    private func count(for record: RecentFolderRecord) -> Int {
        if isCurrent(record) {
            return session.visibleItems.count
        }
        return record.mediaCount
    }

    private func isCurrent(_ record: RecentFolderRecord) -> Bool {
        session.folderURL?.standardizedFileURL.path == record.path
    }
}

/// Path media count — Figma Counter (`50:474`) via `ChromeCounter`.
private struct PathMediaCounter: View {
    let count: Int
    /// Hover (and not selected): Light Plus Darker / Dark Plus Lighter.
    var usesBlend: Bool = false

    var body: some View {
        ChromeCounter(value: count, usesBlend: usesBlend)
    }
}

/// Fitted Path menu widths — longest name+counter gets exactly `pathMenuLabelToCloseGap` before ✕.
/// Capped so the outer shell stays within `pathMaxWidth`.
private enum PathMenuLayout {
    static func folderRowWidth(name: String, count: Int) -> CGFloat {
        let nameWidth = AppFont.textWidth(name, size: DesignTokens.pathFontSize)
        let countWidth = AppFont.textWidth("\(count)", size: DesignTokens.pathCounterFontSize)
        let content =
            DesignTokens.iconSize
            + DesignTokens.pathChipGap
            + nameWidth
            + DesignTokens.pathChipGap
            + countWidth
            + DesignTokens.pathMenuLabelToCloseGap
            + DesignTokens.iconSize
        let ideal = content + DesignTokens.chromeInnerPadding * 2
        return min(ideal, DesignTokens.pathMaxInnerWidth)
    }

    static func selectFolderRowWidth() -> CGFloat {
        let labelWidth = AppFont.textWidth("Select folder", size: DesignTokens.pathFontSize)
        let content =
            DesignTokens.iconSize
            + DesignTokens.chromeInnerGap
            + labelWidth
        return content + DesignTokens.chromeInnerPadding * 2
    }
}

/// Collapsed Path chip content (shell owned by `PathFoldersPanel`).
private struct PathCollapsedChip: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let folderName: String
    let count: Int

    var body: some View {
        HStack(spacing: DesignTokens.pathChipGap) {
            Image(systemName: "folder")
                .font(.system(size: DesignTokens.iconSize, weight: .medium))
                .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
            Text(folderName)
                .appFont(DesignTokens.pathFontSize)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: DesignTokens.iconSize)
            PathMediaCounter(count: count, usesBlend: isHovered)
        }
        .foregroundStyle(theme.text)
        .padding(DesignTokens.chromeInnerPadding)
        .frame(maxWidth: DesignTokens.pathMaxInnerWidth, alignment: .leading)
        .background(isHovered ? theme.chromeQuietFill : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            withAnimation(
                DesignTokens.uiEaseOut(
                    duration: DesignTokens.chromeHoverDuration,
                    reduceMotion: reduceMotion
                )
            ) {
                isHovered = hovering
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(folderName), \(count) items")
    }
}

/// First-open collapsed Path (`4589:5409`): folder.badge.plus + «Select folder» in the shared shell.
private struct PathCollapsedFolderButton: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.chromeInnerGap) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: DesignTokens.iconSize, weight: .medium))
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                Text("Select folder")
                    .appFont(DesignTokens.pathFontSize)
                    .frame(height: DesignTokens.iconSize)
            }
            .foregroundStyle(theme.text)
            .padding(DesignTokens.chromeInnerPadding)
            .background(isHovered ? theme.chromeQuietFill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            if hovering {
                UISoundPlayer.playHover()
            }
            withAnimation(
                DesignTokens.uiEaseOut(
                    duration: DesignTokens.chromeHoverDuration,
                    reduceMotion: reduceMotion
                )
            ) {
                isHovered = hovering
            }
        }
        .accessibilityLabel("Select folder")
    }
}

private struct PathFolderRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let name: String
    let count: Int
    let rowWidth: CGFloat
    var isCurrent: Bool = false
    let onSelect: () -> Void
    let onRemove: () -> Void

    private var fill: Color {
        theme.chromeInteractiveFill(isSelected: isCurrent, isHovered: isHovered)
    }

    private var foreground: Color {
        isCurrent ? theme.chromeSelectedText : theme.text
    }

    var body: some View {
        // Full padded row is the open target (same as PathSelectFolderRow).
        // ✕ sits in an overlay but must stay fixedSize — an expanding Button
        // would swallow clicks across the whole row when hovered.
        Button(action: onSelect) {
            HStack(spacing: DesignTokens.pathChipGap) {
                Image(systemName: "folder")
                    .font(.system(size: DesignTokens.iconSize, weight: .medium))
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                Text(name)
                    .appFont(DesignTokens.pathFontSize)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: DesignTokens.iconSize)
                PathMediaCounter(count: count, usesBlend: isHovered && !isCurrent)
                Spacer(minLength: DesignTokens.pathMenuLabelToCloseGap + DesignTokens.iconSize)
            }
            .foregroundStyle(foreground)
            .padding(DesignTokens.chromeInnerPadding)
            .frame(width: rowWidth, alignment: .leading)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .chromeCursor(.pointingHand)
        .overlay(alignment: .trailing) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(foreground)
                .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                .padding(DesignTokens.pathMenuLabelToCloseGap)
                .contentShape(Rectangle())
                .onTapGesture(perform: onRemove)
                .padding(-DesignTokens.pathMenuLabelToCloseGap)
                .padding(.trailing, DesignTokens.chromeInnerPadding)
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
        }
        .onHover { hovering in
            if hovering {
                UISoundPlayer.playHover()
            }
            if reduceMotion {
                isHovered = hovering
            } else {
                withAnimation(
                    DesignTokens.uiEaseOut(
                        duration: DesignTokens.chromeHoverDuration,
                        reduceMotion: reduceMotion
                    )
                ) {
                    isHovered = hovering
                }
            }
        }
    }
}

private struct PathSelectFolderRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let rowWidth: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.chromeInnerGap) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: DesignTokens.iconSize, weight: .medium))
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                Text("Select folder")
                    .appFont(DesignTokens.pathFontSize)
                    .frame(height: DesignTokens.iconSize)
            }
            .foregroundStyle(theme.text)
            .padding(DesignTokens.chromeInnerPadding)
            .frame(width: rowWidth, alignment: .leading)
            .background(isHovered ? theme.chromeQuietFill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .chromeCursor(.pointingHand)
        .onHover { hovering in
            if hovering {
                UISoundPlayer.playHover()
            }
            if reduceMotion {
                isHovered = hovering
            } else {
                withAnimation(
                    DesignTokens.uiEaseOut(
                        duration: DesignTokens.chromeHoverDuration,
                        reduceMotion: reduceMotion
                    )
                ) {
                    isHovered = hovering
                }
            }
        }
    }
}
