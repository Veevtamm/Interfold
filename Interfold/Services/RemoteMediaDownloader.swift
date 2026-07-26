import Foundation
import ImageIO
import UniformTypeIdentifiers

enum RemoteMediaDownloaderError: Error, LocalizedError, Equatable {
    case emptySelection
    case directoryNotFound
    case httpStatus(Int)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptySelection:
            return "No media selected to download."
        case .directoryNotFound:
            return "Destination folder does not exist."
        case .httpStatus(let code):
            return "Download failed with HTTP \(code)."
        case .writeFailed(let detail):
            return "Could not write file: \(detail)"
        }
    }
}

/// Downloads a caller-chosen subset of parsed assets into a folder.
/// UI: parse once → show list → pass only selected `RemoteMediaAsset`s here.
enum RemoteMediaDownloader {
    struct Options: Sendable, Equatable {
        /// Instagram often serves max-res as WebP; convert to JPEG when saving.
        var convertWebPToJPEG: Bool = true
        var jpegQuality: Double = 0.92
        var overwriteExisting: Bool = false
    }

    struct SavedFile: Sendable, Equatable, Identifiable {
        let id: String
        let asset: RemoteMediaAsset
        let fileURL: URL

        init(asset: RemoteMediaAsset, fileURL: URL) {
            self.asset = asset
            self.fileURL = fileURL
            self.id = fileURL.path
        }
    }

    /// Saves only the provided assets (already filtered by UI selection).
    /// `onProgress(done, total)` is called on the cooperative thread after each file.
    static func download(
        _ assets: [RemoteMediaAsset],
        to directory: URL,
        options: Options = Options(),
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> [SavedFile] {
        guard !assets.isEmpty else {
            throw RemoteMediaDownloaderError.emptySelection
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw RemoteMediaDownloaderError.directoryNotFound
        }

        let total = assets.count
        var saved: [SavedFile] = []
        saved.reserveCapacity(total)
        onProgress?(0, total)
        for asset in assets {
            let file = try await downloadOne(asset, to: directory, options: options)
            saved.append(file)
            onProgress?(saved.count, total)
        }
        return saved
    }

    /// Convenience: keep assets whose `id` is in `selectedIDs` (order preserved).
    static func download(
        from allAssets: [RemoteMediaAsset],
        selectedIDs: Set<String>,
        to directory: URL,
        options: Options = Options(),
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> [SavedFile] {
        let selected = allAssets.filter { selectedIDs.contains($0.id) }
        return try await download(selected, to: directory, options: options, onProgress: onProgress)
    }

    // MARK: - Private

    private static func downloadOne(
        _ asset: RemoteMediaAsset,
        to directory: URL,
        options: Options
    ) async throws -> SavedFile {
        var headers: [String: String] = [:]
        if let referer = asset.referer {
            headers["Referer"] = referer.absoluteString
        }

        let (data, response) = try await SocialHTTP.get(
            asset.downloadURL,
            extraHeaders: headers,
            retries: 3
        )
        guard (200..<300).contains(response.statusCode) else {
            throw RemoteMediaDownloaderError.httpStatus(response.statusCode)
        }

        var payload = data
        var fileName = asset.suggestedFileName

        if options.convertWebPToJPEG,
           asset.kind != .video,
           isWebP(fileName: fileName, data: data),
           let jpeg = jpegData(fromWebP: data, quality: options.jpegQuality) {
            payload = jpeg
            fileName = replacingPathExtension(fileName, with: "jpg")
        }

        let destination = uniqueURL(
            in: directory,
            preferredName: fileName,
            overwrite: options.overwriteExisting
        )

        do {
            try payload.write(to: destination, options: .atomic)
        } catch {
            throw RemoteMediaDownloaderError.writeFailed(error.localizedDescription)
        }

        return SavedFile(asset: asset, fileURL: destination)
    }

    private static func isWebP(fileName: String, data: Data) -> Bool {
        if fileName.lowercased().hasSuffix(".webp") { return true }
        // RIFF....WEBP
        guard data.count >= 12 else { return false }
        return data[0] == 0x52 && data[1] == 0x49 && data[2] == 0x46 && data[3] == 0x46
            && data[8] == 0x57 && data[9] == 0x45 && data[10] == 0x42 && data[11] == 0x50
    }

    private static func jpegData(fromWebP data: Data, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let mutable = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutable,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        let clamped = min(max(quality, 0.1), 1.0)
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: clamped,
        ]
        CGImageDestinationAddImage(destination, image, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutable as Data
    }

    private static func replacingPathExtension(_ fileName: String, with ext: String) -> String {
        let url = URL(fileURLWithPath: fileName)
        return url.deletingPathExtension().appendingPathExtension(ext).lastPathComponent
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
