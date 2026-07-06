import XCTest
@testable import BrowserTabSearch

final class ProviderTests: XCTestCase {
    private let fs = String(TabRowParser.fieldSeparator)

    func testSafariListRunsSafariListScriptAndParses() async throws {
        let runner = MockRunner()
        runner.result = .success("1\(fs)2\(fs)Apple\(fs)https://apple.com\n")
        let provider = SafariProvider(runner: runner)
        let tabs = try await provider.listTabs()
        XCTAssertEqual(runner.invocations.first?.script, "safari-list")
        XCTAssertEqual(runner.invocations.first?.arguments, [])
        XCTAssertEqual(tabs, [Tab(browser: .safari, windowIndex: 1, tabIndex: 2,
                                  title: "Apple", url: "https://apple.com")])
    }

    func testSafariFocusPassesWindowAndTabIndex() async throws {
        let runner = MockRunner()
        let provider = SafariProvider(runner: runner)
        let tab = Tab(browser: .safari, windowIndex: 2, tabIndex: 5, title: "", url: "")
        try await provider.focus(tab)
        XCTAssertEqual(runner.invocations.first?.script, "safari-focus")
        XCTAssertEqual(runner.invocations.first?.arguments, ["2", "5"])
    }

    func testChromiumListPassesAppNameAndTagsBrowser() async throws {
        let runner = MockRunner()
        runner.result = .success("1\(fs)1\(fs)Docs\(fs)https://docs.new\n")
        let provider = ChromiumProvider(browser: .brave, runner: runner)
        let tabs = try await provider.listTabs()
        XCTAssertEqual(runner.invocations.first?.script, "chromium-list")
        XCTAssertEqual(runner.invocations.first?.arguments, ["Brave Browser"])
        XCTAssertEqual(tabs.first?.browser, .brave)
    }

    func testChromiumFocusPassesAppNameWindowAndTab() async throws {
        let runner = MockRunner()
        let provider = ChromiumProvider(browser: .chrome, runner: runner)
        let tab = Tab(browser: .chrome, windowIndex: 3, tabIndex: 7, title: "", url: "")
        try await provider.focus(tab)
        XCTAssertEqual(runner.invocations.first?.script, "chromium-focus")
        XCTAssertEqual(runner.invocations.first?.arguments, ["Google Chrome", "3", "7"])
    }

    func testDiaListRunsDiaListScriptAndParses() async throws {
        let runner = MockRunner()
        runner.result = .success("1\(fs)3\(fs)Slack\(fs)https://app.slack.com\n")
        let provider = DiaProvider(runner: runner)
        let tabs = try await provider.listTabs()
        XCTAssertEqual(runner.invocations.first?.script, "dia-list")
        XCTAssertEqual(runner.invocations.first?.arguments, [])
        XCTAssertEqual(tabs, [Tab(browser: .dia, windowIndex: 1, tabIndex: 3,
                                  title: "Slack", url: "https://app.slack.com")])
    }

    func testDiaFocusPassesWindowAndTabIndex() async throws {
        let runner = MockRunner()
        let provider = DiaProvider(runner: runner)
        let tab = Tab(browser: .dia, windowIndex: 1, tabIndex: 4, title: "", url: "")
        try await provider.focus(tab)
        XCTAssertEqual(runner.invocations.first?.script, "dia-focus")
        XCTAssertEqual(runner.invocations.first?.arguments, ["1", "4"])
    }

    func testPermissionErrorPropagates() async {
        let runner = MockRunner()
        runner.result = .failure(ScriptError.permissionDenied)
        let provider = SafariProvider(runner: runner)
        do {
            _ = try await provider.listTabs()
            XCTFail("expected throw")
        } catch ScriptError.permissionDenied {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }
}
