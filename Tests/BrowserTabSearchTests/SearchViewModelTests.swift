import XCTest
@testable import BrowserTabSearch

@MainActor
final class SearchViewModelTests: XCTestCase {
    private func tab(_ title: String, window: Int = 1, index: Int = 1) -> Tab {
        Tab(browser: .safari, windowIndex: window, tabIndex: index,
            title: title, url: "https://\(title.lowercased()).com")
    }

    /// A view model with pick history isolated to a throwaway file.
    private func makeVM() -> SearchViewModel {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("bts-picks-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return SearchViewModel(pickHistory: PickHistory(fileURL: file))
    }

    func testEmptyQueryShowsAllTabs() {
        let vm = makeVM()
        vm.setTabs([tab("Alpha"), tab("Beta")])
        XCTAssertEqual(vm.results.map(\.tab.title), ["Alpha", "Beta"])
    }

    func testTypingFiltersResults() {
        let vm = makeVM()
        vm.setTabs([tab("Alpha"), tab("Beta")])
        vm.query = "alp"
        XCTAssertEqual(vm.results.map(\.tab.title), ["Alpha"])
    }

    func testQueryChangeResetsSelection() {
        let vm = makeVM()
        vm.setTabs([tab("Alpha"), tab("Album", index: 2), tab("Beta", index: 3)])
        vm.moveSelection(by: 1)
        XCTAssertEqual(vm.selectedIndex, 1)
        vm.query = "al"
        XCTAssertEqual(vm.selectedIndex, 0)
    }

    func testMoveSelectionClampsAtBounds() {
        let vm = makeVM()
        vm.setTabs([tab("Alpha"), tab("Beta", index: 2)])
        vm.moveSelection(by: -1)
        XCTAssertEqual(vm.selectedIndex, 0)
        vm.moveSelection(by: 5)
        XCTAssertEqual(vm.selectedIndex, 1)
    }

    func testMoveSelectionOnEmptyResultsIsSafe() {
        let vm = makeVM()
        vm.moveSelection(by: 1)
        XCTAssertEqual(vm.selectedIndex, 0)
    }

    func testSubmitCallsOnSubmitWithSelectedTab() {
        let vm = makeVM()
        let tabs = [tab("Alpha"), tab("Beta", index: 2)]
        vm.setTabs(tabs)
        var submitted: Tab?
        vm.onSubmit = { submitted = $0 }
        vm.moveSelection(by: 1)
        vm.submit()
        XCTAssertEqual(submitted, tabs[1])
    }

    func testSubmitWithNoResultsDoesNothing() {
        let vm = makeVM()
        var submitted: Tab?
        vm.onSubmit = { submitted = $0 }
        vm.submit()
        XCTAssertNil(submitted)
    }

    func testIdenticalTabsCollapseIntoOneRowWithCount() {
        let vm = makeVM()
        // Same page open five times across windows (the real calendar case),
        // plus one distinct tab.
        let dupes = (1...5).map { tab("Calendar", window: $0) }
        vm.setTabs(dupes + [tab("Beta")])
        XCTAssertEqual(vm.results.count, 2)
        XCTAssertEqual(vm.results[0].tab.title, "Calendar")
        XCTAssertEqual(vm.results[0].count, 5)
        XCTAssertEqual(vm.results[1].count, 1)
    }

    func testDuplicateAcrossBrowsersIsNotCollapsed() {
        let vm = makeVM()
        let safari = tab("Docs")
        let chrome = Tab(browser: .chrome, windowIndex: 1, tabIndex: 1,
                         title: "Docs", url: "https://docs.com")
        vm.setTabs([safari, chrome])
        XCTAssertEqual(vm.results.count, 2, "same page in different browsers stays distinct")
    }

    func testPickedTabsFloatToTopOfEmptyQuery() {
        let vm = makeVM()
        let tabs = [tab("Alpha"), tab("Beta", index: 2), tab("Gamma", index: 3)]
        vm.setTabs(tabs)
        // pick Gamma twice
        vm.moveSelection(by: 2)
        vm.submit()
        vm.submit()
        vm.setTabs(tabs)   // fresh refresh arrives
        XCTAssertEqual(vm.results.first?.tab.title, "Gamma",
                       "frequently picked tab must lead the empty-query list")
    }
}
