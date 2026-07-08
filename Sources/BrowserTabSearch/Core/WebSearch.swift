import Foundation

/// Turns a raw query into a search URL, opened in the user's default browser.
/// One template constant — swap `base` to change engines. The browser's own
/// configured engine can't be read reliably on macOS, so Google (the factory
/// default of Chrome and most browsers) is the pragmatic choice.
enum WebSearch {
    private static let base = "https://www.google.com/search?q="

    static func url(for query: String) -> URL {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // Encode against RFC 3986 *unreserved* only, so sub-delimiters like `&`
        // and `+` in the query are percent-escaped rather than corrupting the
        // URL. (URLComponents notoriously leaves `&`/`+` in query values alone.)
        let unreserved = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
        return URL(string: base + encoded)!
    }
}
