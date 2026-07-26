import Foundation

/// Persisted app preferences (theme, chrome, gallery layout). Folder bookmarks stay in `BookmarkStore`.
enum UserPreferencesStore {
    private static let themeKey = "prefs.theme"
    private static let soundsKey = "prefs.soundsEnabled"
    private static let autoplayKey = "prefs.autoplayEnabled"
    private static let chromeKey = "prefs.chromeVisible"
    private static let columnsKey = "prefs.columnCount"
    private static let sortKey = "prefs.sortMode"
    private static let sortOrderKey = "prefs.sortOrder"

    struct Snapshot: Equatable {
        var theme: AppTheme
        var soundsEnabled: Bool
        var autoplayEnabled: Bool
        var chromeVisible: Bool
        var columnCount: Int
        var sortMode: GallerySortMode
        var sortOrder: GallerySortOrder
    }

    static func load() -> Snapshot {
        let defaults = UserDefaults.standard
        let theme = AppTheme(rawValue: defaults.string(forKey: themeKey) ?? "") ?? .light
        let sounds = defaults.object(forKey: soundsKey) as? Bool ?? true
        let autoplay = defaults.object(forKey: autoplayKey) as? Bool ?? false
        let chrome = defaults.object(forKey: chromeKey) as? Bool ?? true
        let columnsRaw = defaults.object(forKey: columnsKey) as? Int
            ?? GalleryLayoutSettings.default.columns
        let columns = min(
            max(columnsRaw, DesignTokens.columnCountMin),
            DesignTokens.columnCountMax
        )
        let sort = GallerySortMode(rawValue: defaults.string(forKey: sortKey) ?? "") ?? .folder
        let sortOrder = GallerySortOrder(rawValue: defaults.string(forKey: sortOrderKey) ?? "")
            ?? .descending
        return Snapshot(
            theme: theme,
            soundsEnabled: sounds,
            autoplayEnabled: autoplay,
            chromeVisible: chrome,
            columnCount: columns,
            sortMode: sort,
            sortOrder: sortOrder
        )
    }

    static func save(_ snapshot: Snapshot) {
        let defaults = UserDefaults.standard
        defaults.set(snapshot.theme.rawValue, forKey: themeKey)
        defaults.set(snapshot.soundsEnabled, forKey: soundsKey)
        defaults.set(snapshot.autoplayEnabled, forKey: autoplayKey)
        defaults.set(snapshot.chromeVisible, forKey: chromeKey)
        defaults.set(snapshot.columnCount, forKey: columnsKey)
        defaults.set(snapshot.sortMode.rawValue, forKey: sortKey)
        defaults.set(snapshot.sortOrder.rawValue, forKey: sortOrderKey)
    }
}
