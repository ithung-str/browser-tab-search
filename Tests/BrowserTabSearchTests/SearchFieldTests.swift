import XCTest
import AppKit
@testable import BrowserTabSearch

@MainActor
final class SearchFieldTests: XCTestCase {
    func testTypingUpdatesQueryAndFiltersResults() {
        let picks = FileManager.default.temporaryDirectory
            .appendingPathComponent("bts-picks-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: picks) }
        let vm = SearchViewModel(pickHistory: PickHistory(fileURL: picks))
        vm.setTabs([
            Tab(browser: .chrome, windowIndex: 1, tabIndex: 1, title: "Structural Management Tools", url: "https://tools.structuralcollective.nl/sales"),
            Tab(browser: .chrome, windowIndex: 1, tabIndex: 2, title: "Structural – Calendar - Week of 6 July", url: "https://calendar.google.com/calendar/u/0/r/week"),
            Tab(browser: .chrome, windowIndex: 1, tabIndex: 3, title: "Volkskrant", url: "https://www.volkskrant.nl/"),
        ])
        XCTAssertEqual(vm.results.count, 3, "empty query shows all")

        let coordinator = SearchField.Coordinator(viewModel: vm)
        let field = NSTextField()
        field.stringValue = "calendar"
        coordinator.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))

        XCTAssertEqual(vm.query, "calendar", "coordinator must write typed text to the view model")
        XCTAssertEqual(vm.results.map(\.tab.title), ["Structural – Calendar - Week of 6 July"],
                       "results must filter to the calendar tab only")
    }
}
