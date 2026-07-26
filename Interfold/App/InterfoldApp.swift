import SwiftUI

@main
struct InterfoldApp: App {
    @StateObject private var session: AppSession

    init() {
        FontRegistration.registerBundledFonts()
        UISoundPlayer.prepare()
        _session = StateObject(wrappedValue: AppSession())
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                .onAppear {
                    session.restoreBookmarkIfPossible()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") {
                    session.openFolder()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
        }
    }
}
