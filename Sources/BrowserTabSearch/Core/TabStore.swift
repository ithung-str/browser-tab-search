import AppKit

/// In-memory snapshot of all open tabs. Stale-while-revalidate:
/// the UI always renders from `tabs`; `refresh()` replaces per-browser
/// slices only on success, so a hung browser keeps its last snapshot.
@MainActor
final class TabStore {
    private(set) var tabs: [Tab] = []
    private(set) var permissionIssues: [Browser] = []
    private(set) var staleBrowsers: [Browser] = []   // browsers whose last refresh failed; their rows are stale
    var onUpdate: (() -> Void)?

    private var byBrowser: [Browser: [Tab]] = [:]
    private var isRefreshing = false
    private var emptyRetryAttempts = 0
    private let providers: [any TabProvider]
    private let openURL: (URL) -> Void
    private let retryDelay: TimeInterval

    init(
        providers: [any TabProvider],
        openURL: @escaping (URL) -> Void = { url in _ = NSWorkspace.shared.open(url) },
        retryDelay: TimeInterval = 10
    ) {
        self.providers = providers
        self.openURL = openURL
        self.retryDelay = retryDelay
    }

    func refresh() async {
        // A second show() while the previous refresh is still in flight would
        // interleave slice updates; the in-flight one delivers via onUpdate anyway.
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var denied: [Browser] = []
        var stale: [Browser] = []
        // Snapshot the running set ONCE and reuse it for both the fetch and the
        // cleanup below. isRunning() (NSRunningApplication) can momentarily report
        // a live browser as not-running around Space/display switches; re-checking
        // it after the fetch let the cleanup wipe tabs we'd just successfully
        // listed — the whole panel would go empty while diagnostics said "OK N tabs".
        let runningProviders = providers.filter { $0.isRunning() }
        let runningBrowsers = Set(runningProviders.map(\.browser))
        var diag: [String] = ["refresh @ \(Date()) running=\(runningProviders.map(\.browser.rawValue))"]

        await withTaskGroup(of: (Browser, Result<[Tab], Error>).self) { group in
            for provider in runningProviders {
                group.addTask {
                    do {
                        return (provider.browser, .success(try await provider.listTabs()))
                    } catch {
                        return (provider.browser, .failure(error))
                    }
                }
            }
            for await (browser, result) in group {
                switch result {
                case .success(let fresh):
                    let previous = byBrowser[browser] ?? []
                    if fresh.isEmpty && !previous.isEmpty {
                        // A running browser that had tabs and suddenly reports zero
                        // is far more likely a transient scripting hiccup than the
                        // user closing every window — keep serving the old slice.
                        stale.append(browser)
                        diag.append("  \(browser.rawValue): OK but EMPTY — kept \(previous.count) stale tabs")
                    } else {
                        byBrowser[browser] = fresh
                        diag.append("  \(browser.rawValue): OK \(fresh.count) tabs")
                    }
                case .failure(let error):
                    diag.append("  \(browser.rawValue): FAIL \(String(describing: error))")
                    if (error as? ScriptError) == .permissionDenied {
                        denied.append(browser)
                    } else {
                        stale.append(browser)   // keep the old slice; mark it stale
                    }
                }
            }
        }

        for provider in providers where !runningBrowsers.contains(provider.browser) {
            byBrowser[provider.browser] = []
        }

        tabs = byBrowser.values.flatMap { $0 }.sorted {
            ($0.browser.rawValue, $0.windowIndex, $0.tabIndex)
                < ($1.browser.rawValue, $1.windowIndex, $1.tabIndex)
        }
        diag.append("  => \(tabs.count) tabs total")
        permissionIssues = denied.sorted { $0.rawValue < $1.rawValue }
        staleBrowsers = stale.sorted { $0.rawValue < $1.rawValue }

        // First-run recovery: right after (re)install, the Automation consent
        // prompts block the scripts until answered — the refresh times out and
        // there is no previous snapshot to fall back on. Keep retrying quietly
        // so tabs appear by themselves the moment the user grants access.
        if tabs.isEmpty, !(denied.isEmpty && stale.isEmpty), emptyRetryAttempts < 8 {
            emptyRetryAttempts += 1
            diag.append("  scheduling retry #\(emptyRetryAttempts) in \(Int(retryDelay))s")
            let delay = retryDelay
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                await self?.refresh()
            }
        } else if !tabs.isEmpty {
            emptyRetryAttempts = 0
        }
        Self.logDiagnostics(diag)
        onUpdate?()
    }

    /// Always-on lightweight diagnostics for a personal tool: every refresh
    /// appends its per-browser outcome to /tmp/bts-refresh.log (self-truncating),
    /// so "why is my list empty/stale?" is answerable after the fact.
    private static func logDiagnostics(_ lines: [String]) {
        // Unit tests drive refresh() through MockProviders; keep their fake
        // outcomes out of the real app's diagnostic trail. (Env-var checks are
        // toolchain-dependent; the XCTest runtime class is a reliable tell.)
        guard NSClassFromString("XCTestCase") == nil else { return }
        let path = "/tmp/bts-refresh.log"
        var text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        if text.count > 200_000 { text = "" }
        text += lines.joined(separator: "\n") + "\n"
        try? text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// Re-lists the browser first so a tab that moved since the snapshot is
    /// found again by URL; a tab that's gone entirely reopens as a new tab.
    func focus(_ tab: Tab) async {
        guard let provider = providers.first(where: { $0.browser == tab.browser }) else { return }
        let fresh = (try? await provider.listTabs()) ?? []
        let target = fresh.contains(tab) ? tab : fresh.first { $0.url == tab.url }
        if let target {
            try? await provider.focus(target)
        } else if let url = URL(string: tab.url) {
            openURL(url)
        }
    }
}
