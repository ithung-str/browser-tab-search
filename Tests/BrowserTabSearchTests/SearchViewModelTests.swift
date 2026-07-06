import XCTest
@testable import BrowserTabSearch

@MainActor
final class SearchViewModelTests: XCTestCase {
    private func tab(_ title: String) -> Tab {
        Tab(browser: .safari, windowIndex: 1, tabIndex: 1, title: title, url: "https://\(title.lowercased()).com")
    }

    func testEmptyQueryShowsAllTabs() {
        let vm = SearchViewModel()
        vm.setTabs([tab("Alpha"), tab("Beta")])
        XCTAssertEqual(vm.results.map(\.title), ["Alpha", "Beta"])
    }

    func testTypingFiltersResults() {
        let vm = SearchViewModel()
        vm.setTabs([tab("Alpha"), tab("Beta")])
        vm.query = "alp"
        XCTAssertEqual(vm.results.map(\.title), ["Alpha"])
    }

    func testQueryChangeResetsSelection() {
        let vm = SearchViewModel()
        vm.setTabs([tab("Alpha"), tab("Album"), tab("Beta")])
        vm.moveSelection(by: 1)
        XCTAssertEqual(vm.selectedIndex, 1)
        vm.query = "al"
        XCTAssertEqual(vm.selectedIndex, 0)
    }

    func testMoveSelectionClampsAtBounds() {
        let vm = SearchViewModel()
        vm.setTabs([tab("Alpha"), tab("Beta")])
        vm.moveSelection(by: -1)
        XCTAssertEqual(vm.selectedIndex, 0)
        vm.moveSelection(by: 5)
        XCTAssertEqual(vm.selectedIndex, 1)
    }

    func testMoveSelectionOnEmptyResultsIsSafe() {
        let vm = SearchViewModel()
        vm.moveSelection(by: 1)
        XCTAssertEqual(vm.selectedIndex, 0)
    }

    func testSubmitCallsOnSubmitWithSelectedTab() {
        let vm = SearchViewModel()
        let tabs = [tab("Alpha"), tab("Beta")]
        vm.setTabs(tabs)
        var submitted: Tab?
        vm.onSubmit = { submitted = $0 }
        vm.moveSelection(by: 1)
        vm.submit()
        XCTAssertEqual(submitted, tabs[1])
    }

    func testSubmitWithNoResultsDoesNothing() {
        let vm = SearchViewModel()
        var submitted: Tab?
        vm.onSubmit = { submitted = $0 }
        vm.submit()
        XCTAssertNil(submitted)
    }
}
