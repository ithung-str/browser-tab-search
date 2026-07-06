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

    func testMultiTokenMatchesRegardlessOfOrder() {
        let tabs = [tab("Google Drive", "https://drive.google.com"),
                    tab("GitHub", "https://github.com")]
        // tokens out of order still match the same tab
        XCTAssertEqual(FuzzyMatcher.rank(query: "drive google", tabs: tabs).map(\.title), ["Google Drive"])
        XCTAssertEqual(FuzzyMatcher.rank(query: "google drive", tabs: tabs).map(\.title), ["Google Drive"])
    }

    func testEveryTokenMustMatch() {
        let tabs = [tab("Google Drive", "https://drive.google.com")]
        // "spreadsheet" matches neither title nor URL → tab is dropped
        XCTAssertTrue(FuzzyMatcher.rank(query: "google spreadsheet", tabs: tabs).isEmpty)
    }

    func testTokensCanMatchAcrossTitleAndURL() {
        // "issues" is only in the title; "github" is only in the URL — both satisfied
        let tab = tab("Issues · structural/app", "https://github.com/structural/app/issues")
        XCTAssertEqual(FuzzyMatcher.rank(query: "github issues", tabs: [tab]).count, 1)
    }

    func testMatchingIsDiacriticInsensitive() {
        let tabs = [tab("Café Menu", "https://example.com")]
        XCTAssertEqual(FuzzyMatcher.rank(query: "cafe", tabs: tabs).count, 1)
    }

    func testWhitespaceOnlyQueryReturnsAllTabs() {
        let tabs = [tab("A", "https://a.com"), tab("B", "https://b.com")]
        XCTAssertEqual(FuzzyMatcher.rank(query: "   ", tabs: tabs), tabs)
    }
}
