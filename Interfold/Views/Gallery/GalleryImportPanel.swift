import AppKit
import SwiftUI

/// Figma Open Add from link (`4666:498` → `4666:642` → `4666:751`) / Open Add from C (`4665:219`).
struct GalleryImportPanel: View {
    @ObservedObject var session: AppSession
    @ObservedObject var importSession: ImportSession
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Max height so panel stays ≥12px from window bottom; content hugs otherwise.
    var maxHeight: CGFloat

    init(session: AppSession, maxHeight: CGFloat) {
        self.session = session
        self.importSession = session.importSession
        self.maxHeight = maxHeight
    }

    private var panelAnimation: Animation? {
        DesignTokens.uiEaseOut(
            duration: DesignTokens.importPanelFadeDuration,
            reduceMotion: reduceMotion
        )
    }

    private var isClipboard: Bool {
        importSession.source == .clipboard
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if importSession.showsDownloadChrome {
                // Figma `4606:24367`: only black Download/Paste chip (no files / save folder).
                downloadChromeChip
                    .transition(.opacity)
            } else if showsMediaNotFoundChip {
                // Same shell as Looking up — empty clipboard.
                GalleryImportStatusChip(kind: .mediaNotFound)
                    .transition(.opacity)
            } else if showsContentPanel {
                VStack(alignment: .trailing, spacing: DesignTokens.importPanelGap) {
                    if importSession.phase == .ready {
                        saveFolderChip
                    }
                    contentPanel
                }
                .transition(.chromePanel(anchor: .topTrailing))
            }
        }
        .frame(width: DesignTokens.importPanelWidth, alignment: .topTrailing)
        .frame(maxHeight: maxHeight, alignment: .top)
        .animation(panelAnimation, value: importSession.phase)
        .animation(panelAnimation, value: importSession.assets.count)
        .animation(panelAnimation, value: importSession.clipboardItems.count)
        .onChange(of: importSession.phase) { phase in
            guard phase == .finished else { return }
            Task {
                try? await Task.sleep(nanoseconds: DesignTokens.importDismissDelayNanoseconds)
                guard importSession.phase == .finished else { return }
                withAnimation(
                    DesignTokens.uiEaseOut(
                        duration: DesignTokens.importExitDuration,
                        reduceMotion: reduceMotion
                    )
                ) {
                    session.closeImport()
                }
            }
        }
    }

    private var showsMediaNotFoundChip: Bool {
        isClipboard
            && importSession.phase == .failed
            && importSession.clipboardItems.isEmpty
    }

    private var showsContentPanel: Bool {
        switch importSession.phase {
        case .ready:
            if isClipboard {
                return !importSession.clipboardItems.isEmpty
            }
            return !importSession.assets.isEmpty
        case .failed:
            // Clipboard empty / unsupported link use dedicated chips instead.
            if isClipboard || importSession.isUnsupportedLink {
                return false
            }
            return true
        case .idle, .parsing, .downloading, .finished:
            return false
        }
    }

    /// White shell + selected black inner (Figma Content/Bot while downloading).
    private var downloadChromeChip: some View {
        HStack(spacing: DesignTokens.settingsSegmentGap) {
            Image(systemName: isClipboard ? "doc.on.clipboard" : "arrow.down.to.line")
                .font(.system(size: 13, weight: .medium))
                .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
            Text(downloadLabel)
                .appFont(DesignTokens.pathFontSize)
                .frame(height: DesignTokens.iconSize)
        }
        .foregroundStyle(theme.chromeSelectedText)
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignTokens.chromeInnerPadding)
        .background(theme.chromeSelectedFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        .padding(DesignTokens.chromeShellPadding)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
        .allowsHitTesting(false)
    }

    private var saveFolderChip: some View {
        SaveFolderChipButton(
            label: importSession.destinationLabel(galleryRoot: session.folderURL),
            isDisabled: importSession.phase == .downloading
        ) {
            session.chooseImportDestinationFolder()
        }
    }

    private var contentPanel: some View {
        let contentMax = max(maxHeight - saveFolderReserve, 80)
        return ViewThatFits(in: .vertical) {
            // Fits on screen — hug content, no scroll.
            VStack(spacing: DesignTokens.importContentGap) {
                header
                filesList
                downloadButton
            }
            .padding(DesignTokens.chromeShellPadding)
            .background(theme.chromeFill)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
            .fixedSize(horizontal: false, vertical: true)

            // Overflow — only Files scroll; header + Download stay put.
            VStack(spacing: DesignTokens.importContentGap) {
                header
                ScrollView {
                    filesList
                }
                .scrollIndicators(.never)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                downloadButton
            }
            .padding(DesignTokens.chromeShellPadding)
            .frame(maxWidth: .infinity, maxHeight: contentMax, alignment: .top)
            .background(theme.chromeFill)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
        }
        .frame(maxHeight: contentMax, alignment: .top)
    }

    /// Approximate save-folder chip height so Content can use the rest of maxHeight.
    private var saveFolderReserve: CGFloat {
        DesignTokens.importPanelGap + 40
    }

    /// Figma download `52:229` / clipboard `53:289` header — same label for both.
    private var header: some View {
        HStack(spacing: DesignTokens.settingsOptionGap) {
            Text("Select items")
                .appFont(DesignTokens.pathFontSize)
                .foregroundStyle(theme.text)
                .frame(height: DesignTokens.iconSize)
            ChromeCounter(
                value: isClipboard ? importSession.clipboardItems.count : importSession.assets.count
            )
            Spacer(minLength: 0)
        }
        .padding(DesignTokens.chromeInnerPadding)
    }

    @ViewBuilder
    private var filesList: some View {
        LazyVStack(spacing: DesignTokens.importFilesGap) {
            if importSession.phase == .failed, !isClipboard, importSession.assets.isEmpty {
                Text(importSession.errorMessage ?? "Failed to parse link")
                    .font(.system(size: DesignTokens.searchFieldFontSize))
                    .foregroundStyle(theme.text.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(DesignTokens.importRowPadding)
            }

            if isClipboard {
                ForEach(importSession.clipboardItems) { item in
                    ImportSelectableAssetRow(
                        title: item.suggestedFileName,
                        isSelected: importSession.selectedIDs.contains(item.id),
                        isPreviewVisible: importSession.isPreviewVisible(id: item.id),
                        onToggle: { importSession.toggleSelection(id: item.id) },
                        onTogglePreview: { importSession.togglePreviewHidden(id: item.id) },
                        onRename: { importSession.renameAsset(id: item.id, fileName: $0) }
                    ) { hovering in
                        ClipboardAssetPreview(item: item, isPlaying: hovering)
                    }
                }
            } else {
                ForEach(importSession.assets) { asset in
                    ImportSelectableAssetRow(
                        title: asset.suggestedFileName,
                        isSelected: importSession.selectedIDs.contains(asset.id),
                        isPreviewVisible: importSession.isPreviewVisible(id: asset.id),
                        onToggle: { importSession.toggleSelection(id: asset.id) },
                        onTogglePreview: { importSession.togglePreviewHidden(id: asset.id) },
                        onRename: { importSession.renameAsset(id: asset.id, fileName: $0) }
                    ) { hovering in
                        RemoteRefererImage(
                            url: asset.downloadURL,
                            referer: asset.referer,
                            kind: asset.kind,
                            isPlaying: hovering
                        )
                    }
                }
            }
        }
    }

    private var downloadButton: some View {
        DownloadActionButton(
            label: downloadLabel,
            systemName: isClipboard ? "doc.on.clipboard" : "arrow.down.to.line",
            iconPointSize: 13,
            isEnabled: importSession.canDownload,
            canPress: importSession.canDownload
        ) {
            Task {
                if isClipboard {
                    await session.saveClipboardImports()
                } else {
                    await session.downloadSelectedImports()
                }
            }
        }
    }

    private var downloadLabel: String {
        switch importSession.phase {
        case .downloading, .finished:
            let done = importSession.downloadedCount
            let total = max(importSession.downloadTotal, 1)
            let verb = isClipboard ? "Paste" : "Download"
            return "\(verb) \(done)/\(total)"
        default:
            return isClipboard ? "Paste" : "Download"
        }
    }
}

// MARK: - Asset row / preview card

/// Shared import row: checkbox + filename + eye; preview via `preview` builder.
private struct ImportSelectableAssetRow<Preview: View>: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    let isSelected: Bool
    let isPreviewVisible: Bool
    let onToggle: () -> Void
    let onTogglePreview: () -> Void
    let onRename: (String) -> Void
    @ViewBuilder let preview: (Bool) -> Preview

    @State private var isHovered = false
    @State private var isEditingName = false
    @State private var draftName = ""
    @FocusState private var nameFocused: Bool

    private var cardFill: Color {
        isHovered ? theme.chromeQuietFill : Color.clear
    }

    var body: some View {
        VStack(spacing: isPreviewVisible ? DesignTokens.importPreviewRowGap : 0) {
            if isPreviewVisible {
                preview(isHovered)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipped()
            }
            row
        }
        .padding(DesignTokens.importRowPadding)
        .background(cardFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        .onTapGesture {
            if !isEditingName {
                onToggle()
            }
        }
        .chromeCursor(.pointingHand, enabled: !isEditingName)
        .onHover { hovering in
            if hovering { UISoundPlayer.playHover() }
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

    private var row: some View {
        HStack(spacing: DesignTokens.pathChipGap) {
            Button(action: onToggle) {
                Image(systemName: isSelected ? "checkmark.square" : "square")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                    .padding(DesignTokens.importControlHitSlop)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .chromeCursor(.pointingHand)
            .padding(-DesignTokens.importControlHitSlop)

            Group {
                if isEditingName {
                    TextField("", text: $draftName)
                        .appFont(DesignTokens.pathFontSize)
                        .foregroundStyle(theme.text)
                        .textFieldStyle(.plain)
                        .focused($nameFocused)
                        .chromeCursor(.iBeam)
                        .onSubmit { commitRename() }
                        .onExitCommand { cancelRename() }
                } else {
                    Text(title)
                        .appFont(DesignTokens.pathFontSize)
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .highPriorityGesture(
                            TapGesture().onEnded { beginRename() }
                        )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onTogglePreview()
            } label: {
                Image(systemName: isPreviewVisible ? "eye.slash" : "eye")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                    .padding(DesignTokens.importControlHitSlop)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .chromeCursor(.pointingHand)
            .padding(-DesignTokens.importControlHitSlop)
            // Closed + idle: hide eye; open preview or row hover: show.
            .opacity(isPreviewVisible || isHovered ? 1 : 0)
            .allowsHitTesting(isPreviewVisible || isHovered)
        }
        .frame(height: DesignTokens.iconSize)
    }

    private func beginRename() {
        draftName = title
        isEditingName = true
        nameFocused = true
    }

    private func commitRename() {
        onRename(draftName)
        isEditingName = false
        nameFocused = false
    }

    private func cancelRename() {
        isEditingName = false
        nameFocused = false
        draftName = title
    }
}

/// Clipboard preview: in-memory data or ThumbnailCache for file URLs.
/// GIF / video files play muted while the row is hovered.
private struct ClipboardAssetPreview: View {
    @Environment(\.appTheme) private var theme
    let item: ClipboardMediaItem
    var isPlaying: Bool
    @State private var previewImage: NSImage?

    var body: some View {
        ZStack {
            if let previewImage {
                Image(nsImage: previewImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                theme.chromeQuietFill
            }
            if isPlaying, let url = item.sourceFileURL {
                MutedKindPlayback(kind: item.kind, url: url)
                    .transaction { $0.disablesAnimations = true }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.id) {
            previewImage = await loadPreview()
        }
    }

    private func loadPreview() async -> NSImage? {
        if let data = item.data {
            return NSImage(data: data)
        }
        guard let url = item.sourceFileURL else { return nil }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let media = MediaItem(
            url: url,
            kind: item.kind,
            byteSize: Int64(values?.fileSize ?? 0),
            modifiedAt: values?.contentModificationDate ?? .distantPast
        )
        return await ThumbnailCache.shared.image(for: media)
    }
}

/// Download / Paste — quiet fill only on hover (same as Save Folder inner).
private struct DownloadActionButton: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let label: String
    var systemName: String = "arrow.down.to.line"
    var iconPointSize: CGFloat = 10
    var isEnabled: Bool = true
    var canPress: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.settingsSegmentGap) {
                Image(systemName: systemName)
                    .font(.system(size: iconPointSize, weight: .medium))
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                Text(label)
                    .appFont(DesignTokens.pathFontSize)
                    .frame(height: DesignTokens.iconSize)
            }
            .foregroundStyle(theme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.chromeInnerPadding)
            .background(isHovered ? theme.chromeQuietFill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .disabled(!canPress)
        .opacity(isEnabled ? 1 : 0.45)
        .onHover { hovering in
            if hovering, canPress { UISoundPlayer.playHover() }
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

/// Save Folder chip — same hover inner (`chromeQuietFill`) as Path / chrome shells.
private struct SaveFolderChipButton: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let label: String
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.pathChipGap) {
                Image(systemName: "folder")
                    .font(.system(size: DesignTokens.iconSize, weight: .medium))
                    .frame(width: DesignTokens.iconSize, height: DesignTokens.iconSize)
                Text(label)
                    .appFont(DesignTokens.pathFontSize)
                    .lineLimit(1)
                    .frame(height: DesignTokens.iconSize)
                Spacer(minLength: 0)
            }
            .foregroundStyle(theme.text)
            .padding(DesignTokens.chromeInnerPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovered ? theme.chromeQuietFill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeInnerCorner, style: .continuous))
            .padding(DesignTokens.chromeShellPadding)
            .background(theme.chromeFill)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
        }
        .buttonStyle(ChromePressButtonStyle())
        .chromeCursor(.pointingHand)
        .disabled(isDisabled)
        .fixedSize(horizontal: false, vertical: true)
        .onHover { hovering in
            if hovering { UISoundPlayer.playHover() }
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

/// Cycles “Looking up.” → “Looking up..” → “Looking up...” while parsing.
private struct LookingUpLabel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleDots = 3

    var body: some View {
        // Invisible full string keeps chip width stable while dots cycle.
        ZStack(alignment: .leading) {
            Text("Looking up...")
                .hidden()
            Text("Looking up" + String(repeating: ".", count: visibleDots))
        }
        .task(id: reduceMotion) {
            guard !reduceMotion else {
                visibleDots = 3
                return
            }
            visibleDots = 1
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: DesignTokens.importLookingUpDotIntervalNanoseconds
                )
                guard !Task.isCancelled else { return }
                visibleDots = visibleDots >= 3 ? 1 : visibleDots + 1
            }
        }
    }
}

/// Figma `4666:642` — status chip in the link-field slot (324 × 40).
struct GalleryImportStatusChip: View {
    enum Kind {
        case lookingUp
        case unsupportedLink
        case mediaNotFound
    }

    @Environment(\.appTheme) private var theme
    var kind: Kind

    var body: some View {
        Group {
            switch kind {
            case .lookingUp:
                LookingUpLabel()
            case .unsupportedLink:
                Text("Only Ig, Tg, X, Pinterest or Tumblr links")
                    .lineLimit(1)
            case .mediaNotFound:
                Text("Media not found")
            }
        }
        .appFont(DesignTokens.pathFontSize)
        .foregroundStyle(theme.text)
        .frame(height: DesignTokens.iconSize)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.chromeInnerPadding)
        .padding(DesignTokens.chromeShellPadding)
        .frame(width: DesignTokens.importPanelWidth, alignment: .leading)
        .background(theme.chromeFill)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.chromeShellCorner, style: .continuous))
        .allowsHitTesting(false)
    }
}

/// Link field flush to link button (Figma `93:876`). No placeholder.
struct GalleryImportLinkField: View {
    @Binding var text: String
    @Binding var isFocused: Bool
    var onSubmit: () -> Void

    var body: some View {
        ChromeTextInputShell(
            text: $text,
            isFocused: $isFocused,
            width: DesignTokens.importLinkFieldWidth,
            onSubmit: onSubmit
        )
    }
}
