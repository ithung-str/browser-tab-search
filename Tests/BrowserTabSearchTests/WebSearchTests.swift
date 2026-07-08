import XCTest
@testable import BrowserTabSearch

final class WebSearchTests: XCTestCase {
    func testBuildsGoogleSearchURL() {
        XCTAssertEqual(
            WebSearch.url(for: "swift lang").absoluteString,
            "https://www.google.com/search?q=swift%20lang"
        )
    }

    func testEncodesReservedCharacters() {
        // A bare & would split the query string into extra params — it must be encoded.
        XCTAssertEqual(
            WebSearch.url(for: "cats & dogs").absoluteString,
            "https://www.google.com/search?q=cats%20%26%20dogs"
        )
    }

    func testTrimsSurroundingWhitespace() {
        XCTAssertEqual(
            WebSearch.url(for: "  swift  ").absoluteString,
            "https://www.google.com/search?q=swift"
        )
    }

    func testEmptyQueryYieldsBareSearchURL() {
        XCTAssertEqual(
            WebSearch.url(for: "").absoluteString,
            "https://www.google.com/search?q="
        )
    }
}
