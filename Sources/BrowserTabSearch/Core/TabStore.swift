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
    private let providers: [any TabProvider]
    private let openURL: (URL) -> Void

    init(
        providers: [any TabProvider],
        openURL: @escaping (URL) -> Void = { url in _ = NSWorkspace.shared.open(url) }
    ) {
        self.providers = providers
        self.openURL = openURL
    }

    func refresh() async {
        var denied: [Browser] = []
        var stale: [Browser] = []

        await withTaskGroup(of: (Browser, Result<[Tab], Error>).self) { group in
            for provider in providers where provider.isRunning() {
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
                    byBrowser[browser] = fresh
                case .failure(let error):
                    if (error as? ScriptError) == .permissionDenied {
                        denied.append(browser)
                    } else {
                        stale.append(browser)   // keep the old slice; mark it stale
                    }
                }
            }
        }

        for provider in providers where !provider.isRunning() {
            byBrowser[provider.browser] = []
        }

        tabs = byBrowser.values.flatMap { $0 }.sorted {
            ($0.browser.rawValue, $0.windowIndex, $0.tabIndex)
                < ($1.browser.rawValue, $1.windowIndex, $1.tabIndex)
        }
        permissionIssues = denied.sorted { $0.rawValue < $1.rawValue }
        staleBrowsers = stale.sorted { $0.rawValue < $1.rawValue }
        onUpdate?()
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
