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

    func testPermissionErrorMessageMapsToPermissionDenied() async throws {
        // osascript prints this to stderr (exit non-zero) when Automation is denied.
        let script = try writeTempScript("error \"Not authorized to send Apple events to Google Chrome. (-1743)\"")
        do {
            _ = try await OsascriptRunner().run(script: script, arguments: [])
            XCTFail("expected throw")
        } catch ScriptError.permissionDenied {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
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

    func testLargeOutputDoesNotDeadlock() async throws {
        // Generate >64KB output to verify concurrent pipe draining prevents deadlock.
        // Start with 100 chars and double 10 times → 102 400 chars (~100 KB).
        let body = """
        on run argv
            set s to "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
            set s to s & s
            set s to s & s
            set s to s & s
            set s to s & s
            set s to s & s
            set s to s & s
            set s to s & s
            set s to s & s
            set s to s & s
            set s to s & s
            return s
        end run
        """
        let script = try writeTempScript(body)
        let out = try await OsascriptRunner(timeout: 30).run(script: script, arguments: [])
        XCTAssertGreaterThanOrEqual(
            out.trimmingCharacters(in: .whitespacesAndNewlines).count,
            50_000,
            "expected ≥50 000 char output; got \(out.count) chars"
        )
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
