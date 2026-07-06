import AppKit

/// Firefox exposes no AppleScript surface at all, so this provider reads the
/// session store (sessionstore-backups/recovery.jsonlz4), which Firefox
/// rewrites within ~15s of any tab change. Listing therefore needs no
/// extension and no Automation permission. True focus-the-existing-tab is
/// impossible without a WebExtension + native messaging host, so focus()
/// opens the tab's URL in Firefox and activates it instead.
struct FirefoxProvider: TabProvider {
    let browser = Browser.firefox
    let profilesDirectory: URL
    let openInFirefox: @Sendable (URL) -> Void

    init(
        profilesDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Firefox/Profiles"),
        openInFirefox: @escaping @Sendable (URL) -> Void = FirefoxProvider.openWithFirefox
    ) {
        self.profilesDirectory = profilesDirectory
        self.openInFirefox = openInFirefox
    }

    func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).isEmpty
    }

    func listTabs() async throws -> [Tab] {
        guard let recovery = newestRecoveryFile() else { return [] }
        let session = try JSONDecoder().decode(Session.self, from: MozLz4.decode(try Data(contentsOf: recovery)))
        // Fallback chain: live windows → last session (Firefox running with all
        // windows closed) → restorable closed windows (where a windowless
        // Firefox actually keeps "your tabs"). First source with real tabs wins.
        let sources = [session.windows, session.lastSessionState?.windows, session.closedWindows]
        for source in sources {
            let tabs = extractTabs(from: source ?? [])
            if !tabs.isEmpty { return tabs }
        }
        return []
    }

    private func extractTabs(from windows: [SessionWindow]) -> [Tab] {
        var tabs: [Tab] = []
        for (w, window) in windows.enumerated() {
            for (t, tab) in (window.tabs ?? []).enumerated() {
                guard let entries = tab.entries, !entries.isEmpty else { continue }
                let index = min(max(tab.index ?? entries.count, 1), entries.count)
                let entry = entries[index - 1]
                guard let url = entry.url, !url.hasPrefix("about:") else { continue }
                tabs.append(Tab(browser: .firefox, windowIndex: w + 1, tabIndex: t + 1,
                                title: entry.title ?? "", url: url))
            }
        }
        return tabs
    }

    func focus(_ tab: Tab) async throws {
        guard let url = URL(string: tab.url) else { return }
        openInFirefox(url)
    }

    /// A machine can have several profiles; the newest session file across all
    /// of them belongs to the Firefox actually in use. Two candidates per
    /// profile: recovery.jsonlz4 (rewritten ~15s while windows are open) and
    /// sessionstore.jsonlz4 (written when the last window closes — the live
    /// session for a windowless-but-running Firefox).
    private func newestRecoveryFile() -> URL? {
        let fm = FileManager.default
        guard let profiles = try? fm.contentsOfDirectory(at: profilesDirectory, includingPropertiesForKeys: nil) else {
            return nil
        }
        return profiles
            .flatMap { [
                $0.appendingPathComponent("sessionstore-backups/recovery.jsonlz4"),
                $0.appendingPathComponent("sessionstore.jsonlz4"),
            ] }
            .filter { fm.fileExists(atPath: $0.path) }
            .max { modificationDate($0) < modificationDate($1) }
    }

    private func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    static let openWithFirefox: @Sendable (URL) -> Void = { url in
        guard let firefox = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Browser.firefox.bundleID) else {
            _ = NSWorkspace.shared.open(url)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: firefox, configuration: configuration)
    }

    // Minimal slice of Firefox's session-store JSON.
    private struct Session: Decodable {
        let windows: [SessionWindow]?
        let lastSessionState: LastSessionState?
        let closedWindows: [SessionWindow]?
        struct LastSessionState: Decodable { let windows: [SessionWindow]? }

        enum CodingKeys: String, CodingKey {
            case windows, lastSessionState
            case closedWindows = "_closedWindows"
        }
    }
    private struct SessionWindow: Decodable { let tabs: [SessionTab]? }
    private struct SessionTab: Decodable {
        let entries: [SessionEntry]?
        let index: Int?
    }
    private struct SessionEntry: Decodable {
        let url: String?
        let title: String?
    }
}
