import XCTest
@testable import BrowserTabSearch

final class CallDetectorTests: XCTestCase {
    func testJoinedMeetCodeIsACall() {
        XCTAssertTrue(CallDetector.isCall("https://meet.google.com/gye-urhy-mbq?authuser=0"))
    }

    func testMeetLandingPagesAreNotCalls() {
        XCTAssertFalse(CallDetector.isCall("https://meet.google.com/landing?authuser=0"))
        XCTAssertFalse(CallDetector.isCall("https://meet.google.com"))
    }

    func testTeamsZoomWebexWherebyAreCalls() {
        XCTAssertTrue(CallDetector.isCall("https://teams.microsoft.com/l/meetup-join/19%3ameeting"))
        XCTAssertTrue(CallDetector.isCall("https://teams.live.com/meet/1234"))
        XCTAssertTrue(CallDetector.isCall("https://us02web.zoom.us/j/123456?pwd=x"))
        XCTAssertTrue(CallDetector.isCall("https://company.webex.com/meet/ivan"))
        XCTAssertTrue(CallDetector.isCall("https://whereby.com/structural"))
    }

    func testSyntheticAppRowsAreCalls() {
        XCTAssertTrue(CallDetector.isCall("app://com.microsoft.teams2"))
    }

    func testOrdinaryPagesAreNotCalls() {
        XCTAssertFalse(CallDetector.isCall("https://calendar.google.com/calendar/u/0/r"))
        XCTAssertFalse(CallDetector.isCall("https://github.com/foo/bar"))
    }
}

@MainActor
final class CallAppProviderTests: XCTestCase {
    func testListsOnlyRunningCallAppsOncePerName() async throws {
        let running: Set<String> = ["com.microsoft.teams2", "com.microsoft.teams", "us.zoom.xos"]
        let provider = CallAppProvider(isAppRunning: { running.contains($0) }, activate: { _ in })
        let tabs = try await provider.listTabs()
        XCTAssertEqual(tabs.map(\.title), ["Microsoft Teams — app", "Zoom — app"],
                       "new+classic Teams collapse to one row; FaceTime not running")
        XCTAssertEqual(tabs.first?.url, "app://com.microsoft.teams2")
    }

    func testNotRunningWhenNoCallAppIsOpen() {
        let provider = CallAppProvider(isAppRunning: { _ in false }, activate: { _ in })
        XCTAssertFalse(provider.isRunning())
    }

    func testFocusActivatesTheApp() async throws {
        final class Box: @unchecked Sendable { var activated: String? }
        let box = Box()
        let provider = CallAppProvider(isAppRunning: { _ in true }, activate: { box.activated = $0 })
        let tab = Tab(browser: .app, windowIndex: 1, tabIndex: 1,
                      title: "Zoom — app", url: "app://us.zoom.xos")
        try await provider.focus(tab)
        XCTAssertEqual(box.activated, "us.zoom.xos")
    }
}

@MainActor
final class CallRankingTests: XCTestCase {
    private func makeVM() -> SearchViewModel {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("bts-picks-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return SearchViewModel(pickHistory: PickHistory(fileURL: file))
    }

    private let liveMeet = Tab(browser: .chrome, windowIndex: 1, tabIndex: 5,
                               title: "Meet – Capacity meeting", url: "https://meet.google.com/gye-urhy-mbq")
    private let landing = Tab(browser: .chrome, windowIndex: 1, tabIndex: 1,
                              title: "Google Meet", url: "https://meet.google.com/landing")
    private let other = Tab(browser: .chrome, windowIndex: 1, tabIndex: 2,
                            title: "Volkskrant", url: "https://www.volkskrant.nl")

    func testJoinedCallFloatsToTopOfEmptyQuery() {
        let vm = makeVM()
        vm.setTabs([landing, other, liveMeet])
        XCTAssertEqual(vm.results.first?.tab.url, liveMeet.url)
    }

    func testTypingCallFindsTheJoinedMeeting() {
        let vm = makeVM()
        vm.setTabs([landing, other, liveMeet])
        vm.query = "call"
        XCTAssertEqual(vm.results.first?.tab.url, liveMeet.url,
                       "the literal word 'call' must match joined-call tabs")
    }

    func testQueryMeetRanksJoinedCallAboveLandingPages() {
        let vm = makeVM()
        vm.setTabs([landing, liveMeet])
        vm.query = "meet"
        XCTAssertEqual(vm.results.first?.tab.url, liveMeet.url)
    }

    func testIdleDesktopAppOnlyFloatsWhenMicIsActive() {
        let vm = makeVM()
        let teams = Tab(browser: .app, windowIndex: 1, tabIndex: 1,
                        title: "Microsoft Teams — app", url: "app://com.microsoft.teams2")
        vm.setTabs([other, teams])
        XCTAssertEqual(vm.results.first?.tab.url, other.url,
                       "idle Teams must not hijack the top spot")
        vm.micActive = true
        XCTAssertEqual(vm.results.first?.tab.url, teams.url,
                       "with the mic hot, the desktop call app leads")
    }
}
