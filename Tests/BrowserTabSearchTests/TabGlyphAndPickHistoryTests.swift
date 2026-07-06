import XCTest
@testable import BrowserTabSearch

final class TabGlyphTests: XCTestCase {
    func testKnownServiceGlyphs() {
        XCTAssertEqual(TabGlyph.symbol(forURL: "https://meet.google.com/abc-defg-hij"), "video.fill")
        XCTAssertEqual(TabGlyph.symbol(forURL: "https://calendar.google.com/calendar/u/0/r"), "calendar")
        XCTAssertEqual(TabGlyph.symbol(forURL: "https://mail.google.com/mail/u/0/#inbox"), "envelope.fill")
        XCTAssertEqual(TabGlyph.symbol(forURL: "https://docs.google.com/spreadsheets/d/x"), "tablecells.fill")
        XCTAssertEqual(TabGlyph.symbol(forURL: "https://docs.google.com/document/d/x"), "doc.text.fill")
        XCTAssertEqual(TabGlyph.symbol(forURL: "https://github.com/foo/bar"), "chevron.left.forwardslash.chevron.right")
        XCTAssertEqual(TabGlyph.symbol(forURL: "http://localhost:3000/app"), "hammer.fill")
        XCTAssertEqual(TabGlyph.symbol(forURL: "https://example.com/report.pdf"), "doc.richtext.fill")
    }

    func testUnknownSiteFallsBackToGlobe() {
        XCTAssertEqual(TabGlyph.symbol(forURL: "https://volkskrant.nl/"), "globe")
    }
}

@MainActor
final class PickHistoryTests: XCTestCase {
    func testBoostGrowsWithPicksAndIsCapped() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("bts-picks-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }

        let history = PickHistory(fileURL: file)
        XCTAssertEqual(history.boost(for: "https://a.com"), 0)
        history.record("https://a.com")
        XCTAssertEqual(history.boost(for: "https://a.com"), 30)
        for _ in 0..<10 { history.record("https://a.com") }
        XCTAssertEqual(history.boost(for: "https://a.com"), 150, "boost caps at 5 picks")
    }

    func testHistoryPersistsAcrossInstances() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("bts-picks-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }

        PickHistory(fileURL: file).record("https://b.com")
        let reloaded = PickHistory(fileURL: file)
        XCTAssertEqual(reloaded.boost(for: "https://b.com"), 30)
    }
}
