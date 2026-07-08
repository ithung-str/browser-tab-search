import XCTest
@testable import BrowserTabSearch

final class AutomationPermissionTests: XCTestCase {
    /// A checker with every OS hook stubbed happy; tests override what they probe.
    private func makeChecker(
        installed: Bool = true,
        running: Bool = true,
        determineResult: OSStatus = 0,
        launchSucceeds: Bool = true,
        onDetermine: (@Sendable (String, Bool) -> Void)? = nil,
        onLaunch: (@Sendable (String) -> Void)? = nil
    ) -> AutomationPermission {
        AutomationPermission(
            isInstalled: { _ in installed },
            isRunning: { _ in running },
            determine: { bundleID, ask in
                onDetermine?(bundleID, ask)
                return determineResult
            },
            launch: { bundleID in
                onLaunch?(bundleID)
                return launchSucceeds
            }
        )
    }

    // MARK: status mapping

    func testStatusGrantedOnNoErr() {
        XCTAssertEqual(makeChecker(determineResult: 0).status(for: .chrome), .granted)
    }

    func testStatusDeniedOnEventNotPermitted() {
        XCTAssertEqual(makeChecker(determineResult: -1743).status(for: .chrome), .denied)
    }

    func testStatusNotDeterminedOnWouldRequireConsent() {
        XCTAssertEqual(makeChecker(determineResult: -1744).status(for: .chrome), .notDetermined)
    }

    func testStatusNotInstalledShortCircuits() {
        var determined = false
        let checker = AutomationPermission(
            isInstalled: { _ in false },
            isRunning: { _ in true },
            determine: { _, _ in determined = true; return 0 },
            launch: { _ in true }
        )
        XCTAssertEqual(checker.status(for: .arc), .notInstalled)
        XCTAssertFalse(determined, "no AE call for an app that isn't installed")
    }

    func testStatusNotRunningShortCircuits() {
        var determined = false
        let checker = AutomationPermission(
            isInstalled: { _ in true },
            isRunning: { _ in false },
            determine: { _, _ in determined = true; return 0 },
            launch: { _ in true }
        )
        XCTAssertEqual(checker.status(for: .safari), .browserNotRunning)
        XCTAssertFalse(determined, "AE permission is unknowable while the app is closed — don't ask")
    }

    func testStatusUnknownErrorMapsToDenied() {
        // Conservative: an unexpected AE error should surface the settings path,
        // not silently pass as granted.
        XCTAssertEqual(makeChecker(determineResult: -1).status(for: .chrome), .denied)
    }

    func testStatusChecksSilently() {
        nonisolated(unsafe) var askedWithPrompt = false
        let checker = makeChecker(onDetermine: { _, ask in if ask { askedWithPrompt = true } })
        _ = checker.status(for: .chrome)
        XCTAssertFalse(askedWithPrompt, "status() must never trigger the consent prompt")
    }

    // MARK: request flow

    func testRequestPromptsWithoutLaunchWhenAlreadyRunning() async {
        nonisolated(unsafe) var launched = false
        nonisolated(unsafe) var askFlag: Bool?
        let checker = makeChecker(
            onDetermine: { _, ask in askFlag = ask },
            onLaunch: { _ in launched = true }
        )
        let result = await checker.request(for: .chrome)
        XCTAssertEqual(result, .granted)
        XCTAssertFalse(launched, "browser already running — no launch")
        XCTAssertEqual(askFlag, true, "request() must ask with the prompt enabled")
    }

    func testRequestLaunchesBrowserWhenNotRunning() async {
        nonisolated(unsafe) var launchedBundle: String?
        let checker = AutomationPermission(
            isInstalled: { _ in true },
            isRunning: { _ in false },
            determine: { _, _ in 0 },
            launch: { bundleID in launchedBundle = bundleID; return true }
        )
        let result = await checker.request(for: .safari)
        XCTAssertEqual(launchedBundle, Browser.safari.bundleID)
        XCTAssertEqual(result, .granted)
    }

    func testRequestGivesUpWhenLaunchFails() async {
        nonisolated(unsafe) var determined = false
        let checker = AutomationPermission(
            isInstalled: { _ in true },
            isRunning: { _ in false },
            determine: { _, _ in determined = true; return 0 },
            launch: { _ in false }
        )
        let result = await checker.request(for: .safari)
        XCTAssertEqual(result, .browserNotRunning)
        XCTAssertFalse(determined, "can't prompt for an app that never came up")
    }

    func testRequestForUninstalledBrowserIsNotInstalled() async {
        let checker = makeChecker(installed: false)
        let result = await checker.request(for: .brave)
        XCTAssertEqual(result, .notInstalled)
    }

    // MARK: warning aggregation

    func testNeedsWarningOnDeniedOrNotDetermined() {
        XCTAssertTrue(AutomationPermission.needsWarning(statuses: [.granted, .denied], permissionIssues: []))
        XCTAssertTrue(AutomationPermission.needsWarning(statuses: [.notDetermined], permissionIssues: []))
    }

    func testNoWarningWhenAllGrantedOrUnknowable() {
        XCTAssertFalse(AutomationPermission.needsWarning(
            statuses: [.granted, .browserNotRunning, .notInstalled], permissionIssues: []))
    }

    func testLivePermissionIssuesAlwaysWarn() {
        XCTAssertTrue(AutomationPermission.needsWarning(statuses: [.granted], permissionIssues: [.chrome]))
    }

    func testScriptableBrowsersExcludeFirefoxAndApps() {
        XCTAssertEqual(AutomationPermission.scriptableBrowsers,
                       [.safari, .chrome, .brave, .edge, .arc, .dia])
        XCTAssertFalse(AutomationPermission.scriptableBrowsers.contains(.firefox))
        XCTAssertFalse(AutomationPermission.scriptableBrowsers.contains(.app))
    }
}
