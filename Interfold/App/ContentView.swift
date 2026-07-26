import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDropTargeted = false

    private var isGalleryMode: Bool {
        if case .gallery = session.mode { return true }
        return false
    }

    var body: some View {
        ZStack {
            session.theme.background
                .ignoresSafeArea()
                .contentShape(Rectangle())

            // Keep gallery mounted under Viewer — remounting LazyVGrid + thumbs on Back felt laggy.
            GalleryView(session: session)
                .opacity(isGalleryMode ? 1 : 0)
                .allowsHitTesting(isGalleryMode)

            if case .viewer(let item) = session.mode {
                ViewerView(session: session, item: item)
            }

            if isDropTargeted, session.folderURL != nil {
                DropFolderOverlay()
                    .transition(.opacity)
            }
        }
        .animation(
            DesignTokens.uiEaseOut(
                duration: DesignTokens.panelFadeDuration,
                reduceMotion: reduceMotion
            ),
            value: isDropTargeted
        )
        .environment(\.appTheme, session.theme)
        .preferredColorScheme(session.theme.colorScheme)
        .background(
            FullSizeContentWindowConfigurator(
                isFullScreen: Binding(
                    get: { session.isWindowFullScreen },
                    set: { session.isWindowFullScreen = $0 }
                )
            )
        )
        .ignoresSafeArea()
        .frame(minWidth: 900, minHeight: 600)
        .dropDestination(for: URL.self) { urls, _ in
            session.openDroppedURLs(urls)
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
    }
}
