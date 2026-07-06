import AppKit

/// Fetches and caches real site favicons (Google's favicon service), keyed by
/// host: memory → disk (~/Library/Application Support/BrowserTabSearch/favicons)
/// → network. Rows fall back to an SF Symbol glyph until an icon arrives; a
/// host that fails to resolve is remembered for the session so it isn't
/// re-fetched on every render.
@MainActor
final class FaviconStore {
    static let shared = FaviconStore()

    private var memory: [String: NSImage] = [:]
    private var failed: Set<String> = []
    private var inFlight: [String: Task<NSImage?, Never>] = [:]
    private let directory: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BrowserTabSearch/favicons")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.directory = base
    }

    func image(forURL urlString: String) async -> NSImage? {
        guard let host = URL(string: urlString)?.host?.lowercased(), !host.isEmpty else { return nil }
        if let cached = memory[host] { return cached }
        if failed.contains(host) { return nil }
        if let running = inFlight[host] { return await running.value }

        let task = Task<NSImage?, Never> { [directory] in
            let file = directory.appendingPathComponent("\(host).png")
            if let onDisk = NSImage(contentsOf: file) { return onDisk }
            guard let endpoint = URL(string: "https://www.google.com/s2/favicons?domain=\(host)&sz=64"),
                  let (data, response) = try? await URLSession.shared.data(from: endpoint),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = NSImage(data: data) else { return nil }
            try? data.write(to: file, options: .atomic)
            return image
        }
        inFlight[host] = task
        let image = await task.value
        inFlight[host] = nil
        if let image {
            memory[host] = image
        } else {
            failed.insert(host)
        }
        return image
    }
}
