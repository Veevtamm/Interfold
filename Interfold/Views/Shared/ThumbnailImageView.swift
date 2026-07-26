import AppKit
import SwiftUI

struct ThumbnailImageView: View {
    @Environment(\.appTheme) private var theme

    let item: MediaItem

    var body: some View {
        // Separate identity so LazyVGrid reuse never keeps another item's @State image.
        ThumbnailImageBody(item: item, placeholder: theme.thumbnailPlaceholder)
            .id(ThumbnailCache.cacheKey(for: item))
    }
}

private struct ThumbnailImageBody: View {
    let item: MediaItem
    let placeholder: Color

    @State private var image: NSImage?
    /// Only paint `image` when it was loaded for this cache key (guards stale @State).
    @State private var imageCacheKey: String?

    private var cacheKey: String { ThumbnailCache.cacheKey(for: item) }

    init(item: MediaItem, placeholder: Color) {
        self.item = item
        self.placeholder = placeholder
        let key = ThumbnailCache.cacheKey(for: item)
        let warm = ThumbnailCache.shared.cachedImage(for: item)
        _image = State(initialValue: warm)
        _imageCacheKey = State(initialValue: warm == nil ? nil : key)
    }

    var body: some View {
        Group {
            if let image, imageCacheKey == cacheKey {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle()
                    .fill(placeholder)
            }
        }
        .task(id: cacheKey) {
            let key = cacheKey
            if let warm = ThumbnailCache.shared.cachedImage(for: item) {
                image = warm
                imageCacheKey = key
                return
            }
            image = nil
            imageCacheKey = nil
            let loaded = await ThumbnailCache.shared.image(for: item)
            guard !Task.isCancelled else { return }
            image = loaded
            imageCacheKey = key
        }
    }
}
