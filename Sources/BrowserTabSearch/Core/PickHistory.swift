import Foundation

/// Remembers which tabs the user actually jumps to, so frequent picks rank
/// higher — the practical stand-in for "recency", since AppleScript exposes no
/// per-tab last-access times. Persisted as a tiny JSON dict keyed by URL.
/// Not thread-safe by design: owned and used exclusively by the main-actor
/// SearchViewModel.
final class PickHistory {
    private var counts: [String: Int]
    private let fileURL: URL

    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BrowserTabSearch")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("picks.json")
    }

    init(fileURL: URL = PickHistory.defaultFileURL()) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([String: Int].self, from: data) {
            counts = stored
        } else {
            counts = [:]
        }
    }

    func record(_ url: String) {
        counts[url, default: 0] += 1
        if let data = try? JSONEncoder().encode(counts) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    /// 30 points per pick, capped — enough to float favourites to the top of
    /// the empty-query view and break ties, without letting an often-picked
    /// tab override a strong direct match (token matches score ~100+ each).
    func boost(for url: String) -> Int {
        min(counts[url] ?? 0, 5) * 30
    }
}
