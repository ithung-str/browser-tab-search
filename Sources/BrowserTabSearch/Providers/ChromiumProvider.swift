import AppKit

struct ChromiumProvider: TabProvider {
    let browser: Browser
    let runner: any ScriptRunning

    init(browser: Browser, runner: any ScriptRunning = OsascriptRunner()) {
        self.browser = browser
        self.runner = runner
    }

    func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).isEmpty
    }

    func listTabs() async throws -> [Tab] {
        let output = try await runner.run(
            script: Scripts.url("chromium-list"),
            arguments: [browser.appName]
        )
        return TabRowParser.parse(output, browser: browser)
    }

    func focus(_ tab: Tab) async throws {
        _ = try await runner.run(
            script: Scripts.url("chromium-focus"),
            arguments: [browser.appName, String(tab.windowIndex), String(tab.tabIndex)]
        )
    }
}
