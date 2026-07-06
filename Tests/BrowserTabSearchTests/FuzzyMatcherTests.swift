import XCTest
@testable import BrowserTabSearch

final class FuzzyMatcherTests: XCTestCase {
    private func tab(_ title: String, _ url: String) -> Tab {
        Tab(browser: .safari, windowIndex: 1, tabIndex: 1, title: title, url: url)
    }

    func testSubstringMatches() {
        XCTAssertNotNil(FuzzyMatcher.score(query: "hub", candidate: "GitHub Repo"))
    }

    func testScatteredLettersDoNotMatch() {
        // "grd" appears as scattered letters but NOT as a contiguous substring —
        // this is the loose-matching behaviour we deliberately removed.
        XCTAssertNil(FuzzyMatcher.score(query: "grd", candidate: "GitHub Repo Dashboard"))
    }

    func testNonSubstringReturnsNil() {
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

    func testWordBoundaryScoresHigherThanInsideWordMatch() {
        let boundary = FuzzyMatcher.score(query: "hub", candidate: "git hub")!   // after a space
        let inside = FuzzyMatcher.score(query: "hub", candidate: "github")!       // mid-word
        XCTAssertGreaterThan(boundary, inside)
    }

    func testEmptyQueryRankReturnsAllTabsInOriginalOrder() {
        let tabs = [tab("A", "https://a.com"), tab("B", "https://b.com")]
        XCTAssertEqual(FuzzyMatcher.rank(query: "", tabs: tabs), tabs)
    }

    func testWhitespaceOnlyQueryReturnsAllTabs() {
        let tabs = [tab("A", "https://a.com"), tab("B", "https://b.com")]
        XCTAssertEqual(FuzzyMatcher.rank(query: "   ", tabs: tabs), tabs)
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

    func testDutchDoesNotMatchScatteredJunk() {
        // Regression: subsequence matching used to surface tabs whose title/URL
        // merely contained d-u-t-c-h scattered about (e.g. long Google URLs).
        let real = tab("Dutch to English Translation", "https://gemini.google.com/app/x")
        let junk = tab("Website", "https://claude.ai/design/p/fa6450d3")
        let junk2 = tab("Search results - Google Drive", "https://drive.google.com/drive/u/0/search")
        let ranked = FuzzyMatcher.rank(query: "dutch", tabs: [junk, junk2, real])
        XCTAssertEqual(ranked.map(\.title), ["Dutch to English Translation"])
    }

    func testMultiTokenMatchesRegardlessOfOrder() {
        let tabs = [tab("Google Drive", "https://drive.google.com"),
                    tab("GitHub", "https://github.com")]
        XCTAssertEqual(FuzzyMatcher.rank(query: "drive google", tabs: tabs).map(\.title), ["Google Drive"])
        XCTAssertEqual(FuzzyMatcher.rank(query: "google drive", tabs: tabs).map(\.title), ["Google Drive"])
    }

    func testEveryTokenMustMatch() {
        let tabs = [tab("Google Drive", "https://drive.google.com")]
        XCTAssertTrue(FuzzyMatcher.rank(query: "google spreadsheet", tabs: tabs).isEmpty)
    }

    func testTokensCanMatchAcrossTitleAndURL() {
        let t = tab("Issues · structural/app", "https://github.com/structural/app/issues")
        XCTAssertEqual(FuzzyMatcher.rank(query: "github issues", tabs: [t]).count, 1)
    }

    func testMatchingIsDiacriticInsensitive() {
        let tabs = [tab("Café Menu", "https://example.com")]
        XCTAssertEqual(FuzzyMatcher.rank(query: "cafe", tabs: tabs).count, 1)
    }
}
