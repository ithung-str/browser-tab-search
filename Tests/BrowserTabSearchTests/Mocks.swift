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

    init(browser: Browser) { self.browser = browser }

    func isRunning() -> Bool { running }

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
