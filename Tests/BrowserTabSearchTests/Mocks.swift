import Foundation
@testable import BrowserTabSearch

final class MockRunner: ScriptRunning, @unchecked Sendable {
    var result: Result<String, Error> = .success("")
    private(set) var invocations: [(script: String, arguments: [String])] = []

    func run(script: URL, arguments: [String]) async throws -> String {
        invocations.append((script.deletingPathExtension().lastPathComponent, arguments))
        return try result.get()
    }
}

final class MockProvider: TabProvider, @unchecked Sendable {
    let browser: Browser
    var running = true
    var tabsToReturn: [Tab] = []
    var listError: Error?
    var focusError: Error?
    private(set) var focused: [Tab] = []
    private(set) var listCallCount = 0

    /// Models the real flakiness of `NSRunningApplication`: a live browser that
    /// momentarily reports as not-running once we've already listed its tabs
    /// (e.g. around a Space/display switch). When set, isRunning() is true until
    /// the first listTabs() completes, then false.
    var stopsAfterListing = false

    init(browser: Browser) { self.browser = browser }

    func isRunning() -> Bool {
        if stopsAfterListing { return running && listCallCount == 0 }
        return running
    }

    func listTabs() async throws -> [Tab] {
        listCallCount += 1
        if let listError { throw listError }
        return tabsToReturn
    }

    func focus(_ tab: Tab) async throws {
        if let focusError { throw focusError }
        focused.append(tab)
    }
}
