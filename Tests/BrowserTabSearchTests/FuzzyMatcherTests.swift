import XCTest
@testable import BrowserTabSearch

final class FuzzyMatcherTests: XCTestCase {
    private func tab(_ title: String, _ url: String) -> Tab {
        Tab(browser: .safari, windowIndex: 1, tabIndex: 1, title: title, url: url)
    }

    func testSubsequenceMatches() {
        XCTAssertNotNil(FuzzyMatcher.score(query: "grd", candidate: "GitHub Repo Dashboard"))
    }

    func testNonSubsequenceReturnsNil() {
        XCTAssertNil(FuzzyMatcher.score(query: "xyz", candidate: "GitHub"))
    }

    func testMatchingIsCaseInsensitive() {
        XCTAssertNotNil(FuzzyMatcher.score(query: "GITHUB", candidate: "github.com"))
    }

    func testEmptyQueryScoresZero() {
        XCTAssertEqual(FuzzyMatcher.score(query: "", candidate: "anything"), 0)
    }

    func testPrefixMatchScoresHigherThanMidStringMatch() {
        let prefix = FuzzyMatcher.score(query: "git", candidate: "github.com")!
        let mid = FuzzyMatcher.score(query: "git", candidate: "my github page")!
        XCTAssertGreaterThan(prefix, mid)
    }

    func testWordBoundaryMatchScoresHigherThanInsideWordMatch() {
        // Greedy matcher takes the first occurrence, so the query must land on a
        // word boundary in the higher-scoring candidate: "wo" hits the start of
        // "world" (after a space) vs. mid-word in "twofold".
        let boundary = FuzzyMatcher.score(query: "wo", candidate: "hello world")!
        let inside = FuzzyMatcher.score(query: "wo", candidate: "twofold")!
        XCTAssertGreaterThan(boundary, inside)
    }

    func testEmptyQueryRankReturnsAllTabsInOriginalOrder() {
        let tabs = [tab("A", "https://a.com"), tab("B", "https://b.com")]
        XCTAssertEqual(FuzzyMatcher.rank(query: "", tabs: tabs), tabs)
    }

    func testRankDropsNonMatchingTabs() {
        let tabs = [tab("Amsterdam", "https://a.nl"), tab("Rotterdam", "https://r.nl")]
        let ranked = FuzzyMatcher.rank(query: "amst", tabs: tabs)
        XCTAssertEqual(ranked.map(\.title), ["Amsterdam"])
    }

    func testRankWeightsTitleAboveURL() {
        let titleHit = tab("Amsterdam Rekentool", "https://example.com/x")
        let urlHit = tab("Something else", "https://amsterdam.nl")
        let ranked = FuzzyMatcher.rank(query: "amsterdam", tabs: [urlHit, titleHit])
        XCTAssertEqual(ranked.first, titleHit)
    }
}
