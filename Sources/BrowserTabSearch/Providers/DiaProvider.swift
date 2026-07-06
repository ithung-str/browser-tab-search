import AppKit

/// Dia (The Browser Company) is Chromium-based but ships its own AppleScript
/// dictionary — no `mode of window`, no `active tab index`, and focusing is a
/// dedicated `focus tab` command. So it gets its own scripts rather than the
/// shared Chromium ones, and is modelled like Safari: a single app, no app-name argument.
struct DiaProvider: TabProvider {
    let browser = Browser.dia
    let runner: any ScriptRunning

    init(runner: any ScriptRunning = OsascriptRunner()) {
        self.runner = runner
    }

    func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).isEmpty
    }

    func listTabs() async throws -> [Tab] {
        let output = try await runner.run(script: Scripts.url("dia-list"), arguments: [])
        return TabRowParser.parse(output, browser: browser)
    }

    func focus(_ tab: Tab) async throws {
        _ = try await runner.run(
            script: Scripts.url("dia-focus"),
            arguments: [String(tab.windowIndex), String(tab.tabIndex)]
        )
    }
}
