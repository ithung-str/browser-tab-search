import AppKit

protocol TabProvider: Sendable {
    var browser: Browser { get }
    func isRunning() -> Bool
    func listTabs() async throws -> [Tab]
    func focus(_ tab: Tab) async throws
}

struct SafariProvider: TabProvider {
    let browser = Browser.safari
    let runner: any ScriptRunning

    init(runner: any ScriptRunning = OsascriptRunner()) {
        self.runner = runner
    }

    func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).isEmpty
    }

    func listTabs() async throws -> [Tab] {
        let output = try await runner.run(script: Scripts.url("safari-list"), arguments: [])
        return TabRowParser.parse(output, browser: browser)
    }

    func focus(_ tab: Tab) async throws {
        _ = try await runner.run(
            script: Scripts.url("safari-focus"),
            arguments: [String(tab.windowIndex), String(tab.tabIndex)]
        )
    }
}
