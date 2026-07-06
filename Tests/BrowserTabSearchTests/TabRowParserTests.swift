import XCTest
@testable import BrowserTabSearch

final class TabRowParserTests: XCTestCase {
    private let fs = String(TabRowParser.fieldSeparator)
    private let rs = String(TabRowParser.rowSeparator)

    func testParsesMultipleRows() {
        let raw = "1\(fs)1\(fs)GitHub\(fs)https://github.com\(rs)1\(fs)2\(fs)Docs\(fs)https://docs.example.com\n"
        let tabs = TabRowParser.parse(raw, browser: .chrome)
        XCTAssertEqual(tabs, [
            Tab(browser: .chrome, windowIndex: 1, tabIndex: 1, title: "GitHub", url: "https://github.com"),
            Tab(browser: .chrome, windowIndex: 1, tabIndex: 2, title: "Docs", url: "https://docs.example.com"),
        ])
    }

    func testTrailingNewlineFromOsascriptIsTrimmed() {
        let raw = "2\(fs)3\(fs)Title\(fs)https://x.com\n"
        XCTAssertEqual(TabRowParser.parse(raw, browser: .safari).first?.url, "https://x.com")
    }

    func testEmptyOutputGivesNoTabs() {
        XCTAssertEqual(TabRowParser.parse("\n", browser: .safari), [])
        XCTAssertEqual(TabRowParser.parse("", browser: .safari), [])
    }

    func testMalformedRowIsSkipped() {
        let raw = "not-a-row\(rs)1\(fs)1\(fs)OK\(fs)https://ok.com"
        XCTAssertEqual(TabRowParser.parse(raw, browser: .brave).map(\.title), ["OK"])
    }

    func testEmptyTitleIsPreserved() {
        let raw = "1\(fs)1\(fs)\(fs)https://x.com"
        XCTAssertEqual(TabRowParser.parse(raw, browser: .safari).first?.title, "")
    }
}
