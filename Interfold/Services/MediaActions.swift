import AppKit

/// Shared media actions for Viewer options and Gallery cell options.
enum MediaActions {
    static func revealInFinder(_ item: MediaItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    static func searchInInternet(_ item: MediaItem) {
        switch item.kind {
        case .image, .gif:
            GoogleImageSearch.open(withFileURL: item.url)
        case .video:
            // Lens can't ingest local video — no empty browser tab.
            break
        }
    }

    static func copyToPasteboard(_ item: MediaItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([item.url as NSURL])
        if item.kind == .image || item.kind == .gif, let image = NSImage(contentsOf: item.url) {
            pasteboard.writeObjects([image])
        }
    }
}
