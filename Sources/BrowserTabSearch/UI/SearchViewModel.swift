import Foundation

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet { updateResults() }
    }
    @Published private(set) var results: [Tab] = []
    @Published var selectedIndex: Int = 0
    @Published var permissionIssues: [Browser] = []
    @Published var staleBrowsers: [Browser] = []
    @Published var showCount: Int = 0
    @Published var isLoading: Bool = false

    var onSubmit: (Tab) -> Void = { _ in }
    var onDismiss: () -> Void = {}

    private var allTabs: [Tab] = []

    func setTabs(_ tabs: [Tab]) {
        allTabs = tabs
        updateResults()
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), results.count - 1)
    }

    func submit() {
        guard results.indices.contains(selectedIndex) else { return }
        onSubmit(results[selectedIndex])
    }

    private func updateResults() {
        results = FuzzyMatcher.rank(query: query, tabs: allTabs)
        selectedIndex = 0
    }
}
