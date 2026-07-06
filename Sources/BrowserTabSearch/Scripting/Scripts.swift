import Foundation

enum Scripts {
    static func url(_ name: String) -> URL {
        guard let url = Bundle.module.url(
            forResource: name, withExtension: "applescript", subdirectory: "Resources"
        ) else {
            fatalError("Bundled script missing: \(name).applescript")
        }
        return url
    }
}
