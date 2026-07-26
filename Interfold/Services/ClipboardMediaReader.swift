import AppKit
import Foundation

enum ClipboardMediaReaderError: Error, LocalizedError, Equatable {
    case empty
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .empty:
            return "Media not found"
        case .writeFailed(let detail):
            return "Could not write file: \(detail)"
        }
    }
}

/// One media item resolved from the system pasteboard (not yet saved).
struct ClipboardMediaItem: Identifiable, Equatable {
    let id: String
    let kind: MediaKind
    let suggestedFileName: String
    /// Bytes for an in-memory paste (PNG/JPEG/…).
    let data: Data?
    /// File URL paste — copy into the destination on Save.
    let sourceFileURL: URL?

    init(
        id: String? = nil,
        kind: MediaKind,
        suggestedFileName: String,
        data: Data? = nil,
        sourceFileURL: URL? = nil,
        index: Int = 0
    ) {
        self.kind = kind
        self.suggestedFileName = suggestedFileName
        self.data = data
        self.sourceFileURL = sourceFileURL
        if let id {
            self.id = id
        } else if let sourceFileURL {
            self.id = "clipboard-file:\(sourceFileURL.path)#\(index)"
        } else {
            self.id = "clipboard-data:\(index)-\(suggestedFileName)-\(data?.count ?? 0)"
        }
    }

    func withFileName(_ fileName: String) -> ClipboardMediaItem {
        ClipboardMediaItem(
            id: id,
            kind: kind,
            suggestedFileName: fileName,
            data: data,
            sourceFileURL: sourceFileURL
        )
    }
}

/// Reads supported media from `NSPasteboard.general`.
enum ClipboardMediaReader {
    /// Supported social post URL in the pasteboard, if any (string or non-file URL).
    static func supportedSocialLink(from pasteboard: NSPasteboard = .general) -> String? {
        if let raw = pasteboard.string(forType: .string) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = trimmed
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? trimmed
            if let url = URL(string: candidate), SocialPostParser.platform(for: url) != nil {
                return candidate
            }
        }

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            for url in urls where !url.isFileURL {
                if SocialPostParser.platform(for: url) != nil {
                    return url.absoluteString
                }
            }
        }
        return nil
    }

    static func read(from pasteboard: NSPasteboard = .general) throws -> [ClipboardMediaItem] {
        let fromFiles = readFileURLs(from: pasteboard)
        if !fromFiles.isEmpty { return fromFiles }

        let fromImages = readImages(from: pasteboard)
        if !fromImages.isEmpty { return fromImages }

        throw ClipboardMediaReaderError.empty
    }

    /// Writes clipboard items into `directory`. Returns saved file URLs in order.
    static func save(
        _ items: [ClipboardMediaItem],
        to directory: URL,
        overwriteExisting: Bool = false,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) throws -> [URL] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw RemoteMediaDownloaderError.directoryNotFound
        }
        guard !items.isEmpty else {
            throw RemoteMediaDownloaderError.emptySelection
        }

        let total = items.count
        var saved: [URL] = []
        saved.reserveCapacity(total)
        onProgress?(0, total)

        for item in items {
            let destination = uniqueURL(
                in: directory,
                preferredName: item.suggestedFileName,
                overwrite: overwriteExisting
            )
            if let source = item.sourceFileURL {
                do {
                    if overwriteExisting, FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.copyItem(at: source, to: destination)
                } catch {
                    throw ClipboardMediaReaderError.writeFailed(error.localizedDescription)
                }
            } else if let data = item.data {
                do {
                    try data.write(to: destination, options: .atomic)
                } catch {
                    throw ClipboardMediaReaderError.writeFailed(error.localizedDescription)
                }
            } else {
                throw ClipboardMediaReaderError.writeFailed("Missing clipboard payload.")
            }
            saved.append(destination)
            onProgress?(saved.count, total)
        }
        return saved
    }

    // MARK: - Private

    private static func readFileURLs(from pasteboard: NSPasteboard) -> [ClipboardMediaItem] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
        ]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
        else { return [] }

        var items: [ClipboardMediaItem] = []
        for (index, url) in urls.enumerated() {
            guard let kind = MediaExtensions.kind(for: url) else { continue }
            items.append(
                ClipboardMediaItem(
                    kind: kind,
                    suggestedFileName: url.lastPathComponent,
                    sourceFileURL: url,
                    index: index
                )
            )
        }
        return items
    }

    private static func readImages(from pasteboard: NSPasteboard) -> [ClipboardMediaItem] {
        guard let images = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage]
        else { return [] }

        var items: [ClipboardMediaItem] = []
        for (index, image) in images.enumerated() {
            guard let payload = pngData(from: image) else { continue }
            let name = images.count == 1 ? "Image1.png" : "Image\(index + 1).png"
            items.append(
                ClipboardMediaItem(
                    kind: .image,
                    suggestedFileName: name,
                    data: payload,
                    index: index
                )
            )
        }
        return items
    }

    private static func pngData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    private static func uniqueURL(in directory: URL, preferredName: String, overwrite: Bool) -> URL {
        let preferred = directory.appendingPathComponent(preferredName)
        if overwrite || !FileManager.default.fileExists(atPath: preferred.path) {
            return preferred
        }
        let base = preferred.deletingPathExtension().lastPathComponent
        let ext = preferred.pathExtension
        var index = 2
        while true {
            let name = ext.isEmpty ? "\(base)-\(index)" : "\(base)-\(index).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }
}
