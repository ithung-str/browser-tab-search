# Browser Tab Search Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native macOS menu-bar app that opens a Spotlight-style panel on ⌥Space to fuzzy-search open tabs across Safari and Chromium browsers and jump to the selected tab.

**Architecture:** Swift Package Manager executable. Four units: (1) app shell + global hotkey, (2) `TabProvider` protocol with Safari/Chromium implementations backed by standalone AppleScript files run via `osascript`, (3) an in-memory `TabStore` doing stale-while-revalidate refresh and stale-tab recovery, (4) a pure fuzzy matcher feeding a SwiftUI panel hosted in a non-activating `NSPanel`.

**Tech Stack:** Swift 5.9+, SwiftUI + AppKit, XCTest, `KeyboardShortcuts` (sindresorhus) as the only dependency, AppleScript via `/usr/bin/osascript`.

**Spec:** `docs/superpowers/specs/2026-07-06-browser-tab-search-design.md`

## Global Constraints

- Platform: macOS 14+ (`platforms: [.macOS(.v14)]`) — needed for SwiftUI `.onKeyPress`.
- Only external dependency: `KeyboardShortcuts` from `https://github.com/sindresorhus/KeyboardShortcuts`, `from: "2.0.0"`.
- Default hotkey: ⌥Space (Option+Space), user-configurable via `KeyboardShortcuts`.
- Browsers at launch: Safari, Chrome, Brave, Edge, Arc. Firefox is out of scope.
- Chrome incognito windows are filtered out (in the AppleScript, `mode of window is not "incognito"`).
- AppleScript sources are standalone `.applescript` files (runnable via `osascript`), bundled as SPM resources.
- Search matches tab title + URL only. No page content, no persistent index.
- Personal tool: ad-hoc codesigning only, no sandbox, no notarization.
- Tests: XCTest, run with `swift test`.
- All work happens in `/Users/ivanthung/code/structural/browser-tab-search` (already a git repo).

## File Structure

```
Package.swift
Sources/BrowserTabSearch/
  main.swift                      # NSApplication bootstrap
  AppDelegate.swift               # status item, hotkey, wiring
  Core/
    Models.swift                  # Browser enum, Tab struct
    FuzzyMatcher.swift            # pure scoring + ranking
    TabRowParser.swift            # delimiter output -> [Tab]
    TabStore.swift                # snapshot cache, refresh, focus w/ recovery
  Scripting/
    ScriptRunning.swift           # protocol + ScriptError
    OsascriptRunner.swift         # Process wrapper around /usr/bin/osascript
    Scripts.swift                 # bundled-resource locator
  Providers/
    SafariProvider.swift
    ChromiumProvider.swift
  UI/
    SearchViewModel.swift
    SearchView.swift              # SwiftUI panel content + TabRow + VisualEffectView
    SearchPanel.swift             # NSPanel subclass
    SearchPanelController.swift   # show/hide/toggle, wiring to TabStore
  Resources/
    safari-list.applescript
    safari-focus.applescript
    chromium-list.applescript
    chromium-focus.applescript
Tests/BrowserTabSearchTests/
  FuzzyMatcherTests.swift
  TabRowParserTests.swift
  OsascriptRunnerTests.swift
  ProviderTests.swift
  TabStoreTests.swift
  SearchViewModelTests.swift
  Mocks.swift
scripts/
  make-app.sh                     # assemble BrowserTabSearch.app
  Info.plist
```

---

### Task 1: SPM project scaffold

**Files:**
- Create: `Package.swift`
- Create: `Sources/BrowserTabSearch/main.swift`
- Create: `.gitignore`

**Interfaces:**
- Consumes: nothing.
- Produces: a building executable target `BrowserTabSearch` and test target `BrowserTabSearchTests` that all later tasks add files to.

- [ ] **Step 1: Create `.gitignore`**

```gitignore
.build/
build/
.DS_Store
*.xcodeproj
.swiftpm/
```

- [ ] **Step 2: Create `Package.swift`**

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BrowserTabSearch",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", from: "2.0.0")
    ],
    targets: [
        .executableTarget(
            name: "BrowserTabSearch",
            dependencies: [
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts")
            ],
            resources: [.copy("Resources")]
        ),
        .testTarget(
            name: "BrowserTabSearchTests",
            dependencies: ["BrowserTabSearch"]
        )
    ]
)
```

- [ ] **Step 3: Create placeholder `Sources/BrowserTabSearch/main.swift`**

```swift
print("BrowserTabSearch — replaced by app bootstrap in Task 9")
```

- [ ] **Step 4: Create the Resources directory with a placeholder so the `.copy` rule resolves**

Run: `mkdir -p Sources/BrowserTabSearch/Resources && touch Sources/BrowserTabSearch/Resources/.gitkeep`

(The real `.applescript` files arrive in Task 4.)

- [ ] **Step 5: Verify it builds**

Run: `swift build`
Expected: `Build complete!` (first run also fetches KeyboardShortcuts).

- [ ] **Step 6: Commit**

```bash
git add .gitignore Package.swift Package.resolved Sources
git commit -m "chore: scaffold SPM executable package"
```

---

### Task 2: Core models + fuzzy matcher

**Files:**
- Create: `Sources/BrowserTabSearch/Core/Models.swift`
- Create: `Sources/BrowserTabSearch/Core/FuzzyMatcher.swift`
- Test: `Tests/BrowserTabSearchTests/FuzzyMatcherTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `enum Browser: String, CaseIterable, Sendable` with cases `.safari, .chrome, .brave, .edge, .arc` and computed `var appName: String`, `var bundleID: String`.
  - `struct Tab: Hashable, Sendable { let browser: Browser; let windowIndex: Int; let tabIndex: Int; let title: String; let url: String }`
  - `enum FuzzyMatcher` with `static func score(query: String, candidate: String) -> Int?` (nil = no match) and `static func rank(query: String, tabs: [Tab]) -> [Tab]`.

- [ ] **Step 1: Write `Sources/BrowserTabSearch/Core/Models.swift`** (models are plain data — no test of their own; they're exercised by every following test)

```swift
enum Browser: String, CaseIterable, Sendable {
    case safari, chrome, brave, edge, arc

    var appName: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .brave: "Brave Browser"
        case .edge: "Microsoft Edge"
        case .arc: "Arc"
        }
    }

    var bundleID: String {
        switch self {
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .brave: "com.brave.Browser"
        case .edge: "com.microsoft.edgemac"
        case .arc: "company.thebrowser.Browser"
        }
    }
}

struct Tab: Hashable, Sendable {
    let browser: Browser
    let windowIndex: Int
    let tabIndex: Int
    let title: String
    let url: String
}
```

- [ ] **Step 2: Write the failing tests — `Tests/BrowserTabSearchTests/FuzzyMatcherTests.swift`**

```swift
import XCTest
@testable import BrowserTabSearch

final class FuzzyMatcherTests: XCTestCase {
    private func tab(_ title: String, _ url: String) -> Tab {
        Tab(browser: .safari, windowIndex: 1, tabIndex: 1, title: title, url: url)
    }

    func testSubsequenceMatches() {
        XCTAssertNotNil(FuzzyMatcher.score(query: "grd", candidate: "GitHub Repo Dashboard"))
    }

    func testNonSubsequenceReturnsNil() {
        XCTAssertNil(FuzzyMatcher.score(query: "xyz", candidate: "GitHub"))
    }

    func testMatchingIsCaseInsensitive() {
        XCTAssertNotNil(FuzzyMatcher.score(query: "GITHUB", candidate: "github.com"))
    }

    func testEmptyQueryScoresZero() {
        XCTAssertEqual(FuzzyMatcher.score(query: "", candidate: "anything"), 0)
    }

    func testPrefixMatchScoresHigherThanMidStringMatch() {
        let prefix = FuzzyMatcher.score(query: "git", candidate: "github.com")!
        let mid = FuzzyMatcher.score(query: "git", candidate: "my github page")!
        XCTAssertGreaterThan(prefix, mid)
    }

    func testWordBoundaryMatchScoresHigherThanInsideWordMatch() {
        let boundary = FuzzyMatcher.score(query: "re", candidate: "carbon report")!
        let inside = FuzzyMatcher.score(query: "re", candidate: "amsterdame")!
        XCTAssertGreaterThan(boundary, inside)
    }

    func testEmptyQueryRankReturnsAllTabsInOriginalOrder() {
        let tabs = [tab("A", "https://a.com"), tab("B", "https://b.com")]
        XCTAssertEqual(FuzzyMatcher.rank(query: "", tabs: tabs), tabs)
    }

    func testRankDropsNonMatchingTabs() {
        let tabs = [tab("Amsterdam", "https://a.nl"), tab("Rotterdam", "https://r.nl")]
        let ranked = FuzzyMatcher.rank(query: "amst", tabs: tabs)
        XCTAssertEqual(ranked.map(\.title), ["Amsterdam"])
    }

    func testRankWeightsTitleAboveURL() {
        let titleHit = tab("Amsterdam Rekentool", "https://example.com/x")
        let urlHit = tab("Something else", "https://amsterdam.nl")
        let ranked = FuzzyMatcher.rank(query: "amsterdam", tabs: [urlHit, titleHit])
        XCTAssertEqual(ranked.first, titleHit)
    }
}
```

- [ ] **Step 3: Run tests to verify they fail**

Run: `swift test --filter FuzzyMatcherTests`
Expected: compile error — `FuzzyMatcher` not defined.

- [ ] **Step 4: Write `Sources/BrowserTabSearch/Core/FuzzyMatcher.swift`**

```swift
enum FuzzyMatcher {
    /// Case-insensitive subsequence match. nil = no match; higher = better.
    /// Bonuses: match at string start, match at word boundary, consecutive matches.
    static func score(query: String, candidate: String) -> Int? {
        if query.isEmpty { return 0 }
        let q = Array(query.lowercased())
        let c = Array(candidate.lowercased())
        var qi = 0
        var total = 0
        var lastMatch = -2
        for (i, ch) in c.enumerated() {
            guard qi < q.count else { break }
            if ch == q[qi] {
                var points = 1
                if i == 0 {
                    points += 8
                } else if !c[i - 1].isLetter && !c[i - 1].isNumber {
                    points += 4
                }
                if i == lastMatch + 1 { points += 2 }
                total += points
                lastMatch = i
                qi += 1
            }
        }
        guard qi == q.count else { return nil }
        return total
    }

    /// Filters to matching tabs, best first. Title matches count double.
    static func rank(query: String, tabs: [Tab]) -> [Tab] {
        if query.isEmpty { return tabs }
        return tabs
            .compactMap { tab -> (Tab, Int)? in
                let titleScore = score(query: query, candidate: tab.title).map { $0 * 2 }
                let urlScore = score(query: query, candidate: tab.url)
                guard let best = [titleScore, urlScore].compactMap({ $0 }).max() else { return nil }
                return (tab, best)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `swift test --filter FuzzyMatcherTests`
Expected: all 9 tests PASS.

- [ ] **Step 6: Commit**

```bash
git add Sources/BrowserTabSearch/Core Tests
git commit -m "feat: add Tab/Browser models and fuzzy matcher"
```

---

### Task 3: AppleScript output parser

**Files:**
- Create: `Sources/BrowserTabSearch/Core/TabRowParser.swift`
- Test: `Tests/BrowserTabSearchTests/TabRowParserTests.swift`

**Interfaces:**
- Consumes: `Tab`, `Browser` (Task 2).
- Produces: `enum TabRowParser` with `static let rowSeparator: Character` (U+001E), `static let fieldSeparator: Character` (U+001F), and `static func parse(_ output: String, browser: Browser) -> [Tab]`. The list AppleScripts emit rows separated by U+001E with fields `windowIndex U+001F tabIndex U+001F title U+001F url`.

- [ ] **Step 1: Write the failing tests — `Tests/BrowserTabSearchTests/TabRowParserTests.swift`**

```swift
import XCTest
@testable import BrowserTabSearch

final class TabRowParserTests: XCTestCase {
    private let fs = String(TabRowParser.fieldSeparator)
    private let rs = String(TabRowParser.rowSeparator)

    func testParsesMultipleRows() {
        let raw = "1\(fs)1\(fs)GitHub\(fs)https://github.com\(rs)1\(fs)2\(fs)Docs\(fs)https://docs.example.com\n"
        let tabs = TabRowParser.parse(raw, browser: .chrome)
        XCTAssertEqual(tabs, [
            Tab(browser: .chrome, windowIndex: 1, tabIndex: 1, title: "GitHub", url: "https://github.com"),
            Tab(browser: .chrome, windowIndex: 1, tabIndex: 2, title: "Docs", url: "https://docs.example.com"),
        ])
    }

    func testTrailingNewlineFromOsascriptIsTrimmed() {
        let raw = "2\(fs)3\(fs)Title\(fs)https://x.com\n"
        XCTAssertEqual(TabRowParser.parse(raw, browser: .safari).first?.url, "https://x.com")
    }

    func testEmptyOutputGivesNoTabs() {
        XCTAssertEqual(TabRowParser.parse("\n", browser: .safari), [])
        XCTAssertEqual(TabRowParser.parse("", browser: .safari), [])
    }

    func testMalformedRowIsSkipped() {
        let raw = "not-a-row\(rs)1\(fs)1\(fs)OK\(fs)https://ok.com"
        XCTAssertEqual(TabRowParser.parse(raw, browser: .brave).map(\.title), ["OK"])
    }

    func testEmptyTitleIsPreserved() {
        let raw = "1\(fs)1\(fs)\(fs)https://x.com"
        XCTAssertEqual(TabRowParser.parse(raw, browser: .safari).first?.title, "")
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter TabRowParserTests`
Expected: compile error — `TabRowParser` not defined.

- [ ] **Step 3: Write `Sources/BrowserTabSearch/Core/TabRowParser.swift`**

```swift
enum TabRowParser {
    static let rowSeparator = Character(UnicodeScalar(30))   // ASCII record separator
    static let fieldSeparator = Character(UnicodeScalar(31)) // ASCII unit separator

    static func parse(_ output: String, browser: Browser) -> [Tab] {
        output
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: rowSeparator)
            .compactMap { row in
                let fields = row.split(separator: fieldSeparator, omittingEmptySubsequences: false)
                    .map(String.init)
                guard fields.count == 4,
                      let windowIndex = Int(fields[0]),
                      let tabIndex = Int(fields[1]) else { return nil }
                return Tab(browser: browser, windowIndex: windowIndex, tabIndex: tabIndex,
                           title: fields[2], url: fields[3])
            }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter TabRowParserTests`
Expected: all 5 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/BrowserTabSearch/Core/TabRowParser.swift Tests/BrowserTabSearchTests/TabRowParserTests.swift
git commit -m "feat: parse AppleScript delimiter output into tabs"
```

---

### Task 4: AppleScript files + osascript runner

**Files:**
- Create: `Sources/BrowserTabSearch/Resources/safari-list.applescript`
- Create: `Sources/BrowserTabSearch/Resources/safari-focus.applescript`
- Create: `Sources/BrowserTabSearch/Resources/chromium-list.applescript`
- Create: `Sources/BrowserTabSearch/Resources/chromium-focus.applescript`
- Create: `Sources/BrowserTabSearch/Scripting/ScriptRunning.swift`
- Create: `Sources/BrowserTabSearch/Scripting/OsascriptRunner.swift`
- Create: `Sources/BrowserTabSearch/Scripting/Scripts.swift`
- Test: `Tests/BrowserTabSearchTests/OsascriptRunnerTests.swift`

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces:
  - `protocol ScriptRunning: Sendable { func run(script: URL, arguments: [String]) async throws -> String }`
  - `enum ScriptError: Error, Equatable { case permissionDenied; case timedOut; case failed(String) }`
  - `struct OsascriptRunner: ScriptRunning` with `init(timeout: TimeInterval = 5)`.
  - `enum Scripts { static func url(_ name: String) -> URL }` — locates a bundled `.applescript` by base name.
  - Four bundled scripts. List scripts emit the Task 3 delimiter format. `chromium-*` take the app name as `item 1 of argv`.

- [ ] **Step 1: Write `Sources/BrowserTabSearch/Resources/safari-list.applescript`**

```applescript
on run
	set fieldSep to character id 31
	set rowSep to character id 30
	set output to {}
	tell application "Safari"
		repeat with w from 1 to count of windows
			repeat with t from 1 to count of tabs of window w
				set theTitle to name of tab t of window w
				if theTitle is missing value then set theTitle to ""
				set theURL to URL of tab t of window w
				if theURL is missing value then set theURL to ""
				set end of output to (w as text) & fieldSep & (t as text) & fieldSep & theTitle & fieldSep & theURL
			end repeat
		end repeat
	end tell
	set AppleScript's text item delimiters to rowSep
	return output as text
end run
```

- [ ] **Step 2: Write `Sources/BrowserTabSearch/Resources/safari-focus.applescript`**

```applescript
on run argv
	set w to (item 1 of argv) as integer
	set t to (item 2 of argv) as integer
	tell application "Safari"
		set current tab of window w to tab t of window w
		set index of window w to 1
		activate
	end tell
end run
```

- [ ] **Step 3: Write `Sources/BrowserTabSearch/Resources/chromium-list.applescript`**

Note: `using terms from application "Google Chrome"` compiles the Chromium suite terminology once, then the `tell application appName` targets whichever Chromium browser is passed in. Requires Google Chrome to be installed (it is, per spec). Incognito windows are skipped here per spec.

```applescript
on run argv
	set appName to item 1 of argv
	set fieldSep to character id 31
	set rowSep to character id 30
	set output to {}
	using terms from application "Google Chrome"
		tell application appName
			repeat with w from 1 to count of windows
				if mode of window w is not equal to "incognito" then
					repeat with t from 1 to count of tabs of window w
						set theTitle to title of tab t of window w
						if theTitle is missing value then set theTitle to ""
						set theURL to URL of tab t of window w
						if theURL is missing value then set theURL to ""
						set end of output to (w as text) & fieldSep & (t as text) & fieldSep & theTitle & fieldSep & theURL
					end repeat
				end if
			end repeat
		end tell
	end using terms from
	set AppleScript's text item delimiters to rowSep
	return output as text
end run
```

- [ ] **Step 4: Write `Sources/BrowserTabSearch/Resources/chromium-focus.applescript`**

```applescript
on run argv
	set appName to item 1 of argv
	set w to (item 2 of argv) as integer
	set t to (item 3 of argv) as integer
	using terms from application "Google Chrome"
		tell application appName
			set active tab index of window w to t
			set index of window w to 1
			activate
		end tell
	end using terms from
end run
```

- [ ] **Step 5: Delete the placeholder**

Run: `rm Sources/BrowserTabSearch/Resources/.gitkeep`

- [ ] **Step 6: Write the failing tests — `Tests/BrowserTabSearchTests/OsascriptRunnerTests.swift`**

These use throwaway scripts in the temp dir, so they run headless with no Automation permission.

```swift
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
```

- [ ] **Step 7: Run tests to verify they fail**

Run: `swift test --filter OsascriptRunnerTests`
Expected: compile error — `OsascriptRunner` not defined.

- [ ] **Step 8: Write `Sources/BrowserTabSearch/Scripting/ScriptRunning.swift`**

```swift
import Foundation

enum ScriptError: Error, Equatable {
    /// macOS Automation (Apple Events) permission missing or denied — osascript error -1743.
    case permissionDenied
    case timedOut
    case failed(String)
}

protocol ScriptRunning: Sendable {
    func run(script: URL, arguments: [String]) async throws -> String
}
```

- [ ] **Step 9: Write `Sources/BrowserTabSearch/Scripting/OsascriptRunner.swift`**

```swift
import Foundation

struct OsascriptRunner: ScriptRunning {
    var timeout: TimeInterval

    init(timeout: TimeInterval = 5) {
        self.timeout = timeout
    }

    func run(script: URL, arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [script.path] + arguments
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            process.terminationHandler = { proc in
                let out = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                if proc.terminationReason == .uncaughtSignal {
                    continuation.resume(throwing: ScriptError.timedOut)
                } else if proc.terminationStatus == 0 {
                    continuation.resume(returning: out)
                } else if err.contains("-1743") {
                    continuation.resume(throwing: ScriptError.permissionDenied)
                } else {
                    continuation.resume(throwing: ScriptError.failed(err))
                }
            }

            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: ScriptError.failed(error.localizedDescription))
                return
            }

            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning { process.terminate() }
            }
        }
    }
}
```

- [ ] **Step 10: Write `Sources/BrowserTabSearch/Scripting/Scripts.swift`**

```swift
import Foundation

enum Scripts {
    static func url(_ name: String) -> URL {
        guard let url = Bundle.module.url(
            forResource: name, withExtension: "applescript", subdirectory: "Resources"
        ) else {
            fatalError("Bundled script missing: \(name).applescript")
        }
        return url
    }
}
```

- [ ] **Step 11: Run tests to verify they pass**

Run: `swift test --filter OsascriptRunnerTests`
Expected: all 4 tests PASS (the timeout test takes ~1s).

- [ ] **Step 12: Manually verify the real scripts against real browsers** (one-time sanity check; Terminal will prompt for Automation permission — grant it)

```bash
osascript Sources/BrowserTabSearch/Resources/safari-list.applescript | head -c 300 | cat -v
osascript Sources/BrowserTabSearch/Resources/chromium-list.applescript "Google Chrome" | head -c 300 | cat -v
osascript Sources/BrowserTabSearch/Resources/safari-focus.applescript 1 1
osascript Sources/BrowserTabSearch/Resources/chromium-focus.applescript "Google Chrome" 1 1
```

Expected: list commands print rows with `^^` / `^_` control chars between fields; focus commands bring the browser forward with window 1 tab 1 selected. (Skip Safari lines if Safari isn't running.)

- [ ] **Step 13: Commit**

```bash
git add Sources/BrowserTabSearch/Resources Sources/BrowserTabSearch/Scripting Tests/BrowserTabSearchTests/OsascriptRunnerTests.swift
git commit -m "feat: add browser AppleScripts and osascript runner"
```

---

### Task 5: Safari and Chromium providers

**Files:**
- Create: `Sources/BrowserTabSearch/Providers/SafariProvider.swift`
- Create: `Sources/BrowserTabSearch/Providers/ChromiumProvider.swift`
- Create: `Tests/BrowserTabSearchTests/Mocks.swift`
- Test: `Tests/BrowserTabSearchTests/ProviderTests.swift`

**Interfaces:**
- Consumes: `Tab`, `Browser`, `TabRowParser`, `ScriptRunning`, `ScriptError`, `Scripts` (Tasks 2–4).
- Produces:
  - `protocol TabProvider: Sendable { var browser: Browser { get }; func isRunning() -> Bool; func listTabs() async throws -> [Tab]; func focus(_ tab: Tab) async throws }` (defined in `SafariProvider.swift`)
  - `struct SafariProvider: TabProvider` with `init(runner: any ScriptRunning = OsascriptRunner())`
  - `struct ChromiumProvider: TabProvider` with `init(browser: Browser, runner: any ScriptRunning = OsascriptRunner())`
  - `final class MockRunner: ScriptRunning` (test target) with `var result: Result<String, Error>` and recorded `invocations: [(script: String, arguments: [String])]`.

- [ ] **Step 1: Write `Tests/BrowserTabSearchTests/Mocks.swift`**

```swift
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
```

(`MockProvider` is used by Task 6; defining both mocks here keeps them in one file.)

- [ ] **Step 2: Write the failing tests — `Tests/BrowserTabSearchTests/ProviderTests.swift`**

```swift
import XCTest
@testable import BrowserTabSearch

final class ProviderTests: XCTestCase {
    private let fs = String(TabRowParser.fieldSeparator)

    func testSafariListRunsSafariListScriptAndParses() async throws {
        let runner = MockRunner()
        runner.result = .success("1\(fs)2\(fs)Apple\(fs)https://apple.com\n")
        let provider = SafariProvider(runner: runner)
        let tabs = try await provider.listTabs()
        XCTAssertEqual(runner.invocations.first?.script, "safari-list")
        XCTAssertEqual(runner.invocations.first?.arguments, [])
        XCTAssertEqual(tabs, [Tab(browser: .safari, windowIndex: 1, tabIndex: 2,
                                  title: "Apple", url: "https://apple.com")])
    }

    func testSafariFocusPassesWindowAndTabIndex() async throws {
        let runner = MockRunner()
        let provider = SafariProvider(runner: runner)
        let tab = Tab(browser: .safari, windowIndex: 2, tabIndex: 5, title: "", url: "")
        try await provider.focus(tab)
        XCTAssertEqual(runner.invocations.first?.script, "safari-focus")
        XCTAssertEqual(runner.invocations.first?.arguments, ["2", "5"])
    }

    func testChromiumListPassesAppNameAndTagsBrowser() async throws {
        let runner = MockRunner()
        runner.result = .success("1\(fs)1\(fs)Docs\(fs)https://docs.new\n")
        let provider = ChromiumProvider(browser: .brave, runner: runner)
        let tabs = try await provider.listTabs()
        XCTAssertEqual(runner.invocations.first?.script, "chromium-list")
        XCTAssertEqual(runner.invocations.first?.arguments, ["Brave Browser"])
        XCTAssertEqual(tabs.first?.browser, .brave)
    }

    func testChromiumFocusPassesAppNameWindowAndTab() async throws {
        let runner = MockRunner()
        let provider = ChromiumProvider(browser: .chrome, runner: runner)
        let tab = Tab(browser: .chrome, windowIndex: 3, tabIndex: 7, title: "", url: "")
        try await provider.focus(tab)
        XCTAssertEqual(runner.invocations.first?.script, "chromium-focus")
        XCTAssertEqual(runner.invocations.first?.arguments, ["Google Chrome", "3", "7"])
    }

    func testPermissionErrorPropagates() async {
        let runner = MockRunner()
        runner.result = .failure(ScriptError.permissionDenied)
        let provider = SafariProvider(runner: runner)
        do {
            _ = try await provider.listTabs()
            XCTFail("expected throw")
        } catch ScriptError.permissionDenied {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }
}
```

- [ ] **Step 3: Run tests to verify they fail**

Run: `swift test --filter ProviderTests`
Expected: compile error — `SafariProvider` not defined.

- [ ] **Step 4: Write `Sources/BrowserTabSearch/Providers/SafariProvider.swift`**

```swift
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
```

- [ ] **Step 5: Write `Sources/BrowserTabSearch/Providers/ChromiumProvider.swift`**

```swift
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
```

- [ ] **Step 6: Run tests to verify they pass**

Run: `swift test --filter ProviderTests`
Expected: all 5 tests PASS.

- [ ] **Step 7: Commit**

```bash
git add Sources/BrowserTabSearch/Providers Tests/BrowserTabSearchTests/Mocks.swift Tests/BrowserTabSearchTests/ProviderTests.swift
git commit -m "feat: add Safari and Chromium tab providers"
```

---

### Task 6: TabStore — snapshot cache, refresh, focus with stale recovery

**Files:**
- Create: `Sources/BrowserTabSearch/Core/TabStore.swift`
- Test: `Tests/BrowserTabSearchTests/TabStoreTests.swift`

**Interfaces:**
- Consumes: `TabProvider` (Task 5), `Tab`, `Browser`, `ScriptError`; tests use `MockProvider` (Task 5).
- Produces:

```swift
@MainActor final class TabStore {
    private(set) var tabs: [Tab]
    private(set) var permissionIssues: [Browser]
    private(set) var staleBrowsers: [Browser]   // browsers whose last refresh failed; their rows are stale
    var onUpdate: (() -> Void)?   // fired after every refresh, on the main actor
    init(providers: [any TabProvider], openURL: @escaping (URL) -> Void = { url in _ = NSWorkspace.shared.open(url) })
    func refresh() async
    func focus(_ tab: Tab) async
}
```

- [ ] **Step 1: Write the failing tests — `Tests/BrowserTabSearchTests/TabStoreTests.swift`**

```swift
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
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter TabStoreTests`
Expected: compile error — `TabStore` not defined.

- [ ] **Step 3: Write `Sources/BrowserTabSearch/Core/TabStore.swift`**

```swift
import AppKit

/// In-memory snapshot of all open tabs. Stale-while-revalidate:
/// the UI always renders from `tabs`; `refresh()` replaces per-browser
/// slices only on success, so a hung browser keeps its last snapshot.
@MainActor
final class TabStore {
    private(set) var tabs: [Tab] = []
    private(set) var permissionIssues: [Browser] = []
    private(set) var staleBrowsers: [Browser] = []
    var onUpdate: (() -> Void)?

    private var byBrowser: [Browser: [Tab]] = [:]
    private let providers: [any TabProvider]
    private let openURL: (URL) -> Void

    init(
        providers: [any TabProvider],
        openURL: @escaping (URL) -> Void = { url in _ = NSWorkspace.shared.open(url) }
    ) {
        self.providers = providers
        self.openURL = openURL
    }

    func refresh() async {
        var denied: [Browser] = []
        var stale: [Browser] = []

        await withTaskGroup(of: (Browser, Result<[Tab], Error>).self) { group in
            for provider in providers where provider.isRunning() {
                group.addTask {
                    do {
                        return (provider.browser, .success(try await provider.listTabs()))
                    } catch {
                        return (provider.browser, .failure(error))
                    }
                }
            }
            for await (browser, result) in group {
                switch result {
                case .success(let fresh):
                    byBrowser[browser] = fresh
                case .failure(let error):
                    if (error as? ScriptError) == .permissionDenied {
                        denied.append(browser)
                    } else {
                        stale.append(browser)   // keep the old slice; mark it stale
                    }
                }
            }
        }

        for provider in providers where !provider.isRunning() {
            byBrowser[provider.browser] = []
        }

        tabs = byBrowser.values.flatMap { $0 }.sorted {
            ($0.browser.rawValue, $0.windowIndex, $0.tabIndex)
                < ($1.browser.rawValue, $1.windowIndex, $1.tabIndex)
        }
        permissionIssues = denied.sorted { $0.rawValue < $1.rawValue }
        staleBrowsers = stale.sorted { $0.rawValue < $1.rawValue }
        onUpdate?()
    }

    /// Re-lists the browser first so a tab that moved since the snapshot is
    /// found again by URL; a tab that's gone entirely reopens as a new tab.
    func focus(_ tab: Tab) async {
        guard let provider = providers.first(where: { $0.browser == tab.browser }) else { return }
        let fresh = (try? await provider.listTabs()) ?? []
        let target = fresh.contains(tab) ? tab : fresh.first { $0.url == tab.url }
        if let target {
            try? await provider.focus(target)
        } else if let url = URL(string: tab.url) {
            openURL(url)
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter TabStoreTests`
Expected: all 9 tests PASS.

- [ ] **Step 5: Run the whole suite**

Run: `swift test`
Expected: all tests PASS.

- [ ] **Step 6: Commit**

```bash
git add Sources/BrowserTabSearch/Core/TabStore.swift Tests/BrowserTabSearchTests/TabStoreTests.swift
git commit -m "feat: add TabStore with stale-while-revalidate and focus recovery"
```

---

### Task 7: SearchViewModel

**Files:**
- Create: `Sources/BrowserTabSearch/UI/SearchViewModel.swift`
- Test: `Tests/BrowserTabSearchTests/SearchViewModelTests.swift`

**Interfaces:**
- Consumes: `Tab`, `Browser`, `FuzzyMatcher` (Task 2).
- Produces:

```swift
@MainActor final class SearchViewModel: ObservableObject {
    @Published var query: String                       // setting it re-ranks results
    @Published private(set) var results: [Tab]
    @Published var selectedIndex: Int
    @Published var permissionIssues: [Browser]
    @Published var staleBrowsers: [Browser]            // rows from these browsers render dimmed
    @Published var showCount: Int                      // bumped by the controller on every panel show; view uses it to refocus the field
    var onSubmit: (Tab) -> Void
    var onDismiss: () -> Void
    func setTabs(_ tabs: [Tab])
    func moveSelection(by delta: Int)
    func submit()
}
```

- [ ] **Step 1: Write the failing tests — `Tests/BrowserTabSearchTests/SearchViewModelTests.swift`**

```swift
import XCTest
@testable import BrowserTabSearch

@MainActor
final class SearchViewModelTests: XCTestCase {
    private func tab(_ title: String) -> Tab {
        Tab(browser: .safari, windowIndex: 1, tabIndex: 1, title: title, url: "https://\(title.lowercased()).com")
    }

    func testEmptyQueryShowsAllTabs() {
        let vm = SearchViewModel()
        vm.setTabs([tab("Alpha"), tab("Beta")])
        XCTAssertEqual(vm.results.map(\.title), ["Alpha", "Beta"])
    }

    func testTypingFiltersResults() {
        let vm = SearchViewModel()
        vm.setTabs([tab("Alpha"), tab("Beta")])
        vm.query = "alp"
        XCTAssertEqual(vm.results.map(\.title), ["Alpha"])
    }

    func testQueryChangeResetsSelection() {
        let vm = SearchViewModel()
        vm.setTabs([tab("Alpha"), tab("Album"), tab("Beta")])
        vm.moveSelection(by: 1)
        XCTAssertEqual(vm.selectedIndex, 1)
        vm.query = "al"
        XCTAssertEqual(vm.selectedIndex, 0)
    }

    func testMoveSelectionClampsAtBounds() {
        let vm = SearchViewModel()
        vm.setTabs([tab("Alpha"), tab("Beta")])
        vm.moveSelection(by: -1)
        XCTAssertEqual(vm.selectedIndex, 0)
        vm.moveSelection(by: 5)
        XCTAssertEqual(vm.selectedIndex, 1)
    }

    func testMoveSelectionOnEmptyResultsIsSafe() {
        let vm = SearchViewModel()
        vm.moveSelection(by: 1)
        XCTAssertEqual(vm.selectedIndex, 0)
    }

    func testSubmitCallsOnSubmitWithSelectedTab() {
        let vm = SearchViewModel()
        let tabs = [tab("Alpha"), tab("Beta")]
        vm.setTabs(tabs)
        var submitted: Tab?
        vm.onSubmit = { submitted = $0 }
        vm.moveSelection(by: 1)
        vm.submit()
        XCTAssertEqual(submitted, tabs[1])
    }

    func testSubmitWithNoResultsDoesNothing() {
        let vm = SearchViewModel()
        var submitted: Tab?
        vm.onSubmit = { submitted = $0 }
        vm.submit()
        XCTAssertNil(submitted)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter SearchViewModelTests`
Expected: compile error — `SearchViewModel` not defined.

- [ ] **Step 3: Write `Sources/BrowserTabSearch/UI/SearchViewModel.swift`**

```swift
import Foundation

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet { updateResults() }
    }
    @Published private(set) var results: [Tab] = []
    @Published var selectedIndex: Int = 0
    @Published var permissionIssues: [Browser] = []
    @Published var staleBrowsers: [Browser] = []
    @Published var showCount: Int = 0

    var onSubmit: (Tab) -> Void = { _ in }
    var onDismiss: () -> Void = {}

    private var allTabs: [Tab] = []

    func setTabs(_ tabs: [Tab]) {
        allTabs = tabs
        updateResults()
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), results.count - 1)
    }

    func submit() {
        guard results.indices.contains(selectedIndex) else { return }
        onSubmit(results[selectedIndex])
    }

    private func updateResults() {
        results = FuzzyMatcher.rank(query: query, tabs: allTabs)
        selectedIndex = 0
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter SearchViewModelTests`
Expected: all 7 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/BrowserTabSearch/UI/SearchViewModel.swift Tests/BrowserTabSearchTests/SearchViewModelTests.swift
git commit -m "feat: add search view model"
```

---

### Task 8: Spotlight-style panel UI

**Files:**
- Create: `Sources/BrowserTabSearch/UI/SearchPanel.swift`
- Create: `Sources/BrowserTabSearch/UI/SearchView.swift`
- Create: `Sources/BrowserTabSearch/UI/SearchPanelController.swift`

**Interfaces:**
- Consumes: `SearchViewModel` (Task 7), `TabStore` (Task 6), `Tab`, `Browser`.
- Produces:
  - `final class SearchPanel: NSPanel` — non-activating, floating, key-capable, hides itself on Esc and on losing key status.
  - `struct SearchView: View` with `init(viewModel: SearchViewModel)`.
  - `@MainActor final class SearchPanelController { init(store: TabStore); func toggle(); func show(); func hide() }`

No unit tests — this is AppKit/SwiftUI glue; it is verified by build here and by the manual smoke test in Task 9.

- [ ] **Step 1: Write `Sources/BrowserTabSearch/UI/SearchPanel.swift`**

```swift
import AppKit

final class SearchPanel: NSPanel {
    init(contentView: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        isOpaque = false
        backgroundColor = .clear
        self.contentView = contentView
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}
```

- [ ] **Step 2: Write `Sources/BrowserTabSearch/UI/SearchView.swift`**

```swift
import SwiftUI
import AppKit

struct SearchView: View {
    @ObservedObject var viewModel: SearchViewModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search tabs…", text: $viewModel.query)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .regular))
                .padding(16)
                .focused($searchFocused)
                .onSubmit { viewModel.submit() }
                .onKeyPress(.downArrow) { viewModel.moveSelection(by: 1); return .handled }
                .onKeyPress(.upArrow) { viewModel.moveSelection(by: -1); return .handled }
                .onKeyPress(.escape) { viewModel.onDismiss(); return .handled }

            Divider()

            if !viewModel.permissionIssues.isEmpty {
                PermissionBanner(browsers: viewModel.permissionIssues)
                Divider()
            }

            if viewModel.results.isEmpty {
                Text(viewModel.query.isEmpty ? "No open tabs found" : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(viewModel.results.enumerated()), id: \.element) { index, tab in
                                TabRow(
                                    tab: tab,
                                    isSelected: index == viewModel.selectedIndex,
                                    isStale: viewModel.staleBrowsers.contains(tab.browser)
                                )
                                .id(index)
                                    .onTapGesture {
                                        viewModel.selectedIndex = index
                                        viewModel.submit()
                                    }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: viewModel.selectedIndex) { _, newIndex in
                        proxy.scrollTo(newIndex)
                    }
                }
            }
        }
        .frame(width: 640, height: 420)
        .background(VisualEffectView())
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .onAppear { searchFocused = true }
        .onChange(of: viewModel.showCount) { _, _ in searchFocused = true }
    }
}

private struct TabRow: View {
    let tab: Tab
    let isSelected: Bool
    let isStale: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.title.isEmpty ? tab.url : tab.title)
                    .lineLimit(1)
                Text(tab.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(tab.browser.appName)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            isSelected ? Color.accentColor.opacity(0.25) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .opacity(isStale ? 0.5 : 1)
        .contentShape(Rectangle())
    }
}

private struct PermissionBanner: View {
    let browsers: [Browser]

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle")
            Text("Grant Automation access for \(browsers.map(\.appName).joined(separator: ", "))")
            Spacer()
            Button("Open System Settings") {
                let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
                NSWorkspace.shared.open(url)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

struct VisualEffectView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
```

- [ ] **Step 3: Write `Sources/BrowserTabSearch/UI/SearchPanelController.swift`**

```swift
import AppKit
import SwiftUI

@MainActor
final class SearchPanelController {
    private let panel: SearchPanel
    private let store: TabStore
    private let viewModel = SearchViewModel()

    init(store: TabStore) {
        self.store = store
        let hosting = NSHostingView(rootView: SearchView(viewModel: viewModel))
        self.panel = SearchPanel(contentView: hosting)

        viewModel.onSubmit = { [weak self] tab in
            guard let self else { return }
            self.hide()
            Task { await self.store.focus(tab) }
        }
        viewModel.onDismiss = { [weak self] in self?.hide() }
        store.onUpdate = { [weak self] in
            guard let self else { return }
            self.viewModel.setTabs(self.store.tabs)
            self.viewModel.permissionIssues = self.store.permissionIssues
            self.viewModel.staleBrowsers = self.store.staleBrowsers
        }
    }

    func toggle() {
        panel.isVisible ? hide() : show()
    }

    func show() {
        viewModel.query = ""
        viewModel.setTabs(store.tabs)          // instant: last snapshot
        viewModel.showCount += 1               // refocus the text field
        positionPanel()
        panel.makeKeyAndOrderFront(nil)
        Task { await store.refresh() }         // revalidate in background
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func positionPanel() {
        guard let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let x = frame.midX - panel.frame.width / 2
        let y = frame.midY - panel.frame.height / 2 + frame.height * 0.12  // slightly above center, like Spotlight
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
```

- [ ] **Step 4: Verify it builds and existing tests still pass**

Run: `swift build && swift test`
Expected: `Build complete!`, all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/BrowserTabSearch/UI
git commit -m "feat: add Spotlight-style search panel UI"
```

---

### Task 9: App shell — status item, hotkey, wiring

**Files:**
- Create: `Sources/BrowserTabSearch/AppDelegate.swift`
- Modify: `Sources/BrowserTabSearch/main.swift` (replace placeholder entirely)

**Interfaces:**
- Consumes: `TabStore`, `SearchPanelController`, providers (Tasks 5–8), `KeyboardShortcuts` package.
- Produces: runnable menu-bar app; `KeyboardShortcuts.Name.toggleTabSearch` (default ⌥Space).

- [ ] **Step 1: Write `Sources/BrowserTabSearch/AppDelegate.swift`**

```swift
import AppKit
import SwiftUI
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleTabSearch = Self("toggleTabSearch", default: .init(.space, modifiers: [.option]))
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var store: TabStore!
    private var panelController: SearchPanelController!
    private var shortcutWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        store = TabStore(providers: [
            SafariProvider(),
            ChromiumProvider(browser: .chrome),
            ChromiumProvider(browser: .brave),
            ChromiumProvider(browser: .edge),
            ChromiumProvider(browser: .arc),
        ])
        panelController = SearchPanelController(store: store)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "magnifyingglass.circle",
            accessibilityDescription: "Browser Tab Search"
        )
        let menu = NSMenu()
        let searchItem = NSMenuItem(title: "Search Tabs", action: #selector(togglePanel), keyEquivalent: "")
        searchItem.target = self
        menu.addItem(searchItem)
        let shortcutItem = NSMenuItem(title: "Set Shortcut…", action: #selector(openShortcutSettings), keyEquivalent: "")
        shortcutItem.target = self
        menu.addItem(shortcutItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        KeyboardShortcuts.onKeyDown(for: .toggleTabSearch) { [weak self] in
            self?.panelController.toggle()
        }

        Task { await store.refresh() }   // warm the snapshot at launch
    }

    @objc private func togglePanel() {
        panelController.toggle()
    }

    @objc private func openShortcutSettings() {
        if shortcutWindow == nil {
            let content = Form {
                KeyboardShortcuts.Recorder("Toggle tab search:", name: .toggleTabSearch)
            }
            .padding(20)
            .frame(width: 320)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 320, height: 80),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Shortcut"
            window.contentView = NSHostingView(rootView: content)
            window.isReleasedWhenClosed = false
            shortcutWindow = window
        }
        shortcutWindow?.center()
        NSApp.activate(ignoringOtherApps: true)
        shortcutWindow?.makeKeyAndOrderFront(nil)
    }
}
```

- [ ] **Step 2: Replace `Sources/BrowserTabSearch/main.swift` entirely with**

```swift
import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
```

- [ ] **Step 3: Build and run the full test suite**

Run: `swift build && swift test`
Expected: `Build complete!`, all tests PASS.

- [ ] **Step 4: Manual smoke test** (run from a terminal; in dev the Automation prompts attribute to the terminal app — grant them)

Run: `swift run`

Checklist:
- Magnifying-glass icon appears in the menu bar; no Dock icon.
- Press ⌥Space → panel appears centered, slightly above middle, search field focused.
- Tabs from running browsers appear (grant Automation prompts on first refresh).
- Typing filters instantly; ↑/↓ move the selection; selection follows scroll.
- Enter on a Chrome tab in another window → that window comes forward with that exact tab active.
- Same for Safari.
- Esc closes the panel; clicking outside closes the panel; ⌥Space toggles it.
- Menu bar → Set Shortcut… opens a recorder window; recording a new shortcut makes it the active hotkey.
- Menu bar → Quit exits cleanly.

Expected: all checklist items pass. If a browser lists but won't focus the right window, the fix belongs in the corresponding `*-focus.applescript`.

- [ ] **Step 5: Commit**

```bash
git add Sources/BrowserTabSearch/AppDelegate.swift Sources/BrowserTabSearch/main.swift
git commit -m "feat: add menu-bar app shell with global hotkey"
```

---

### Task 10: App bundle packaging

**Files:**
- Create: `scripts/Info.plist`
- Create: `scripts/make-app.sh`

**Interfaces:**
- Consumes: the release build of the `BrowserTabSearch` executable and its SPM resource bundle `BrowserTabSearch_BrowserTabSearch.bundle`.
- Produces: `build/BrowserTabSearch.app` — a double-clickable menu-bar app that owns its own Automation permissions (instead of the terminal's).

- [ ] **Step 1: Write `scripts/Info.plist`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>BrowserTabSearch</string>
	<key>CFBundleIdentifier</key>
	<string>nl.structuralcollective.BrowserTabSearch</string>
	<key>CFBundleName</key>
	<string>Browser Tab Search</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSAppleEventsUsageDescription</key>
	<string>Browser Tab Search lists and focuses tabs in your browsers.</string>
</dict>
</plist>
```

- [ ] **Step 2: Write `scripts/make-app.sh`**

```bash
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/BrowserTabSearch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/BrowserTabSearch "$APP/Contents/MacOS/"
cp -R .build/release/BrowserTabSearch_BrowserTabSearch.bundle "$APP/Contents/Resources/"
cp scripts/Info.plist "$APP/Contents/Info.plist"

codesign --force -s - "$APP"

echo "Built $APP"
echo "Install: cp -R $APP /Applications/"
```

- [ ] **Step 3: Make it executable and build the bundle**

Run: `chmod +x scripts/make-app.sh && ./scripts/make-app.sh`
Expected output ends with `Built build/BrowserTabSearch.app`.

- [ ] **Step 4: Manual verification of the bundle**

Run: `open build/BrowserTabSearch.app`

Checklist:
- Menu-bar icon appears (no Dock icon, no terminal).
- ⌥Space opens the panel; first refresh triggers Automation prompts naming **Browser Tab Search** (not the terminal) — grant them (they appear per browser).
- Search + Enter jumps to the right tab.
- Quit from the menu bar.

Optional: add to Login Items via System Settings → General → Login Items → “+” → select `/Applications/BrowserTabSearch.app` after copying it there.

- [ ] **Step 5: Commit**

```bash
git add scripts
git commit -m "feat: add app bundle packaging script"
```

---

## Known Limitations (accepted in spec)

- Firefox is not supported (needs a WebExtension + native messaging host; the `TabProvider` protocol is the seam for adding it).
- Chromium scripts require Google Chrome to be installed (its scripting dictionary supplies the terminology for all Chromium browsers).
- Arc's AppleScript support is partial; if Arc listing fails it degrades gracefully (stale/empty slice, no crash).
- If a background refresh lands while the user is mid-keystroke, the selection resets to the top row.
