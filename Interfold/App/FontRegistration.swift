import CoreText
import Foundation

enum FontRegistration {
    static func registerBundledFonts() {
        let fileNames = [
            "GeistMono-Regular.otf",
        ]
        for name in fileNames {
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            guard let url = Bundle.main.url(forResource: base, withExtension: ext) else {
                continue
            }
            var error: Unmanaged<CFError>?
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
        }
    }
}
