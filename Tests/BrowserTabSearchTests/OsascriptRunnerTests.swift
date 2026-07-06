import XCTest
@testable import BrowserTabSearch

final class OsascriptRunnerTests: XCTestCase {
    private func writeTempScript(_ body: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("bts-test-\(UUID().uuidString).applescript")
        try body.write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testRunsScriptAndReturnsStdout() async throws {
        let script = try writeTempScript("on run argv\nreturn \"hello \" & item 1 of argv\nend run")
        let out = try await OsascriptRunner().run(script: script, arguments: ["world"])
        XCTAssertEqual(out.trimmingCharacters(in: .whitespacesAndNewlines), "hello world")
    }

    func testFailingScriptThrowsFailedWithStderr() async throws {
        let script = try writeTempScript("error \"boom\"")
        do {
            _ = try await OsascriptRunner().run(script: script, arguments: [])
            XCTFail("expected throw")
        } catch let ScriptError.failed(message) {
            XCTAssertTrue(message.contains("boom"))
        }
    }

    func testHungScriptTimesOut() async throws {
        let script = try writeTempScript("delay 30")
        let start = Date()
        do {
            _ = try await OsascriptRunner(timeout: 1).run(script: script, arguments: [])
            XCTFail("expected throw")
        } catch ScriptError.timedOut {
            XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        }
    }

    func testAllFourBrowserScriptsAreBundled() {
        for name in ["safari-list", "safari-focus", "chromium-list", "chromium-focus"] {
            XCTAssertNotNil(
                Bundle.module.url(forResource: name, withExtension: "applescript", subdirectory: "Resources"),
                "missing bundled script: \(name)"
            )
        }
    }
}
