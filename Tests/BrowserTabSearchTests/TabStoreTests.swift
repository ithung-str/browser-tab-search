import XCTest
@testable import BrowserTabSearch

@MainActor
final class TabStoreTests: XCTestCase {
    private func tab(_ browser: Browser, _ w: Int, _ t: Int, _ title: String, _ url: String) -> Tab {
        Tab(browser: browser, windowIndex: w, tabIndex: t, title: title, url: url)
    }

    func testRefreshCollectsFromRunningProvidersOnly() async {
        let safari = MockProvider(browser: .safari)
        safari.tabsToReturn = [tab(.safari, 1, 1, "A", "https://a.com")]
        let chrome = MockProvider(browser: .chrome)
        chrome.running = false
        chrome.tabsToReturn = [tab(.chrome, 1, 1, "B", "https://b.com")]

        let store = TabStore(providers: [safari, chrome], openURL: { _ in })
        await store.refresh()

        XCTAssertEqual(store.tabs.map(\.title), ["A"])
        XCTAssertEqual(chrome.listCallCount, 0)
    }

    func testRetriesAutomaticallyWhileEmptyAndFailing() async {
        // Simulates the first-run consent window: the provider times out (the
        // prompt is blocking osascript) and there is no cached snapshot. The
        // store must retry by itself and pick the tabs up once access works.
        let safari = MockProvider(browser: .safari)
        safari.listError = ScriptError.timedOut
        let store = TabStore(providers: [safari], openURL: { _ in }, retryDelay: 0.05)

        let gotTabs = expectation(description: "tabs arrive via automatic retry")
        store.onUpdate = {
            if !store.tabs.isEmpty { gotTabs.fulfill() }
        }

        await store.refresh()
        XCTAssertEqual(store.tabs, [], "nothing yet while the prompt blocks")

        // "User grants the prompt": the provider starts answering.
        safari.listError = nil
        safari.tabsToReturn = [tab(.safari, 1, 1, "A", "https://a.com")]

        await fulfillment(of: [gotTabs], timeout: 2)
        XCTAssertEqual(store.tabs.map(\.title), ["A"])
    }

    func testEmptySuccessFromRunningBrowserKeepsStaleTabs() async {
        let safari = MockProvider(browser: .safari)
        safari.tabsToReturn = [tab(.safari, 1, 1, "A", "https://a.com")]
        let store = TabStore(providers: [safari], openURL: { _ in })
        await store.refresh()

        safari.tabsToReturn = []   // still running, suddenly reports zero tabs
        await store.refresh()

        XCTAssertEqual(store.tabs.map(\.title), ["A"], "suspicious empty listing must not wipe the snapshot")
        XCTAssertEqual(store.staleBrowsers, [.safari])
    }

    func testRefreshKeepsStaleTabsWhenProviderFails() async {
        let safari = MockProvider(browser: .safari)
        safari.tabsToReturn = [tab(.safari, 1, 1, "A", "https://a.com")]
        let store = TabStore(providers: [safari], openURL: { _ in })
        await store.refresh()

        safari.listError = ScriptError.timedOut
        await store.refresh()

        XCTAssertEqual(store.tabs.map(\.title), ["A"], "stale snapshot must survive a hung browser")
    }

    func testFailedRefreshMarksBrowserStaleUntilItRecovers() async {
        let safari = MockProvider(browser: .safari)
        safari.tabsToReturn = [tab(.safari, 1, 1, "A", "https://a.com")]
        let store = TabStore(providers: [safari], openURL: { _ in })
        await store.refresh()
        XCTAssertEqual(store.staleBrowsers, [])

        safari.listError = ScriptError.timedOut
        await store.refresh()
        XCTAssertEqual(store.staleBrowsers, [.safari])

        safari.listError = nil
        await store.refresh()
        XCTAssertEqual(store.staleBrowsers, [])
    }

    func testRefreshClearsTabsWhenBrowserQuit() async {
        let safari = MockProvider(browser: .safari)
        safari.tabsToReturn = [tab(.safari, 1, 1, "A", "https://a.com")]
        let store = TabStore(providers: [safari], openURL: { _ in })
        await store.refresh()

        safari.running = false
        await store.refresh()

        XCTAssertEqual(store.tabs, [])
    }

    func testFreshlyFetchedTabsSurviveTransientNotRunning() async {
        // Repro for "no tabs on another screen": NSRunningApplication can briefly
        // report a running browser as not-running (around Space/display switches).
        // The post-fetch cleanup must not discard tabs we just successfully listed —
        // otherwise the whole panel goes empty while the diagnostics say "OK N tabs".
        let safari = MockProvider(browser: .safari)
        safari.tabsToReturn = [tab(.safari, 1, 1, "A", "https://a.com")]
        safari.stopsAfterListing = true
        let store = TabStore(providers: [safari], openURL: { _ in })

        await store.refresh()

        XCTAssertEqual(store.tabs.map(\.title), ["A"],
                       "a browser we just listed must not be wiped by a flaky isRunning() recheck")
    }

    func testPermissionDeniedIsSurfaced() async {
        let chrome = MockProvider(browser: .chrome)
        chrome.listError = ScriptError.permissionDenied
        let store = TabStore(providers: [chrome], openURL: { _ in })
        await store.refresh()

        XCTAssertEqual(store.permissionIssues, [.chrome])
    }

    func testOnUpdateFiresAfterRefresh() async {
        let store = TabStore(providers: [MockProvider(browser: .safari)], openURL: { _ in })
        var fired = false
        store.onUpdate = { fired = true }
        await store.refresh()
        XCTAssertTrue(fired)
    }

    func testFocusUnchangedTabFocusesIt() async {
        let safari = MockProvider(browser: .safari)
        let target = tab(.safari, 1, 2, "A", "https://a.com")
        safari.tabsToReturn = [target]
        let store = TabStore(providers: [safari], openURL: { _ in })

        await store.focus(target)

        XCTAssertEqual(safari.focused, [target])
    }

    func testFocusMovedTabRelocatesByURL() async {
        let safari = MockProvider(browser: .safari)
        let stale = tab(.safari, 1, 2, "A", "https://a.com")
        let moved = tab(.safari, 2, 4, "A", "https://a.com")
        safari.tabsToReturn = [moved]
        let store = TabStore(providers: [safari], openURL: { _ in })

        await store.focus(stale)

        XCTAssertEqual(safari.focused, [moved])
    }

    func testFocusGoneTabOpensURL() async {
        let safari = MockProvider(browser: .safari)
        safari.tabsToReturn = []
        var opened: URL?
        let store = TabStore(providers: [safari], openURL: { opened = $0 })

        await store.focus(tab(.safari, 1, 1, "A", "https://a.com"))

        XCTAssertEqual(opened?.absoluteString, "https://a.com")
        XCTAssertEqual(safari.focused, [])
    }
}
