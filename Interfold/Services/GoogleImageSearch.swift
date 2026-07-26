import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Opens Google Lens for a local image by submitting it from the browser itself.
///
/// A bare upload via `URLSession` gets a results URL, but that URL depends on
/// the upload session cookies — opening it in Arc/Safari shows an empty crop
/// and “No matches”. Submitting a multipart form from a local HTML page keeps
/// upload + results in the same browser session.
enum GoogleImageSearch {
    private static let maxPixelSize = 1600
    private static let jpegQuality = 0.88
    private static let tempTTLNanoseconds: UInt64 = 45_000_000_000

    static func open(withFileURL fileURL: URL) {
        Task.detached(priority: .userInitiated) {
            do {
                let htmlURL = try makeBrowserUploadPage(from: fileURL)
                await MainActor.run {
                    _ = NSWorkspace.shared.open(htmlURL)
                }
                try? await Task.sleep(nanoseconds: tempTTLNanoseconds)
                try? FileManager.default.removeItem(at: htmlURL)
            } catch {
                await MainActor.run {
                    if let image = NSImage(contentsOf: fileURL) {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.writeObjects([image])
                    }
                    if let fallback = URL(string: "https://lens.google.com/") {
                        _ = NSWorkspace.shared.open(fallback)
                    }
                }
            }
        }
    }

    private static func makeBrowserUploadPage(from fileURL: URL) throws -> URL {
        let jpeg = try jpegDataForUpload(from: fileURL)
        let base64 = jpeg.base64EncodedString()
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Interfold → Google Lens</title>
        <style>
          html, body { margin: 0; height: 100%; background: #111; color: #eee;
            font: 15px/1.4 -apple-system, BlinkMacSystemFont, sans-serif; }
          main { min-height: 100%; display: grid; place-items: center; padding: 24px; }
          p { opacity: 0.75; }
          input { display: none; }
        </style>
        </head>
        <body>
        <main><p>Opening Google Lens…</p></main>
        <form id="f" method="POST" enctype="multipart/form-data"
              action="https://lens.google.com/upload">
          <input id="inp" type="file" name="encoded_image">
        </form>
        <script>
        (() => {
          const b64 = "\(base64)";
          const bin = Uint8Array.from(atob(b64), c => c.charCodeAt(0));
          const file = new File([bin], "upload.jpg", { type: "image/jpeg" });
          const dt = new DataTransfer();
          dt.items.add(file);
          const inp = document.getElementById("inp");
          inp.files = dt.files;
          if (!inp.files.length) {
            document.querySelector("main").innerHTML =
              "<p>Could not attach the image. Paste it into Google Lens with ⌘V.</p>";
            return;
          }
          document.getElementById("f").submit();
        })();
        </script>
        </body>
        </html>
        """

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("InterfoldLens", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let htmlURL = dir.appendingPathComponent("\(UUID().uuidString).html")
        try html.write(to: htmlURL, atomically: true, encoding: .utf8)
        return htmlURL
    }

    private static func jpegDataForUpload(from fileURL: URL) throws -> Data {
        let sourceData = try Data(contentsOf: fileURL)
        guard let source = CGImageSourceCreateWithData(sourceData as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw SearchError.unreadableImage
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            thumbOptions as CFDictionary
        ) ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw SearchError.unreadableImage
        }

        let mutable = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutable,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw SearchError.unreadableImage
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: jpegQuality
        ]
        CGImageDestinationAddImage(destination, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw SearchError.unreadableImage
        }
        return mutable as Data
    }

    private enum SearchError: Error {
        case unreadableImage
    }
}
