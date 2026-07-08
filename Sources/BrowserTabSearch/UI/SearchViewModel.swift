import Foundation

/// One row in the results list: a representative tab plus how many identical
/// (same browser + title + URL) tabs were collapsed into it.
struct ResultRow: Hashable {
    let tab: Tab
    let count: Int
}

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet { updateResults() }
    }
    @Published private(set) var results: [ResultRow] = []
    @Published var selectedIndex: Int = 0
    @Published var permissionIssues: [Browser] = []
    @Published var staleBrowsers: [Browser] = []
    @Published var showCount: Int = 0
    @Published var isLoading: Bool = false
    @Published var micActive: Bool = false {
        didSet { if micActive != oldValue { updateResults() } }
    }

    var onSubmit: (Tab) -> Void = { _ in }
    var onSearch: (String) -> Void = { _ in }
    var onDismiss: () -> Void = {}

    /// Offer a "search the web" row when the user has typed something that
    /// matches no open tab (and we're not still loading the first snapshot).
    var showWebSearchRow: Bool {
        results.isEmpty
            && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isLoading
    }

    private var allTabs: [Tab] = []
    private let pickHistory: PickHistory

    init(pickHistory: PickHistory = PickHistory()) {
        self.pickHistory = pickHistory
    }

    func setTabs(_ tabs: [Tab]) {
        allTabs = tabs
        updateResults()
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), results.count - 1)
    }

    func submit() {
        if results.indices.contains(selectedIndex) {
            let tab = results[selectedIndex].tab
            pickHistory.record(tab.url)
            onSubmit(tab)
        } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Nothing to focus, but the user typed something — search the web.
            onSearch(query)
        }
    }

    /// Cmd+Return: always search the web for the current query, even when tabs match.
    func submitWebSearch() {
        onSearch(query)
    }

    private func updateResults() {
        let micActive = self.micActive
        let ranked = FuzzyMatcher.rank(
            query: query,
            tabs: allTabs,
            auxiliaryText: { tab in
                CallDetector.isCall(tab.url) ? "call meeting live" : ""
            },
            boost: { [pickHistory] tab in
                var total = pickHistory.boost(for: tab.url)
                if CallDetector.isCall(tab.url) {
                    // Joined-call browser tabs always float to the top. Desktop
                    // call apps (Teams idles in many menu bars all day) only
                    // float while something is actually capturing the mic.
                    if tab.browser != .app || micActive { total += 400 }
                }
                return total
            }
        )
        // Collapse identical tabs (five copies of the same calendar page were
        // real) into one row with a count; the first (best-ranked) represents.
        var rows: [ResultRow] = []
        var rowIndexByKey: [String: Int] = [:]
        for tab in ranked {
            let key = "\(tab.browser.rawValue)|\(tab.title)|\(tab.url)"
            if let index = rowIndexByKey[key] {
                rows[index] = ResultRow(tab: rows[index].tab, count: rows[index].count + 1)
            } else {
                rowIndexByKey[key] = rows.count
                rows.append(ResultRow(tab: tab, count: 1))
            }
        }
        results = rows
        selectedIndex = 0
    }
}
