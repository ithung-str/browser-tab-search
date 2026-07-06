import XCTest
import Compression
@testable import BrowserTabSearch

final class FirefoxProviderTests: XCTestCase {
    // MARK: - helpers

    /// Encode data into Mozilla's jsonlz4 container (inverse of MozLz4.decode).
    private func mozLz4Encode(_ data: Data) -> Data {
        let src = [UInt8](data)
        var dst = [UInt8](repeating: 0, count: src.count + 4096)
        let written = compression_encode_buffer(&dst, dst.count, src, src.count, nil, COMPRESSION_LZ4_RAW)
        var out = MozLz4.magic
        var size = UInt32(littleEndian: UInt32(src.count))
        out.append(Data(bytes: &size, count: 4))
        out.append(Data(dst.prefix(written)))
        return out
    }

    /// Write a session JSON as recovery.jsonlz4 into `profiles/<name>/sessionstore-backups/`.
    @discardableResult
    private func writeProfile(_ profilesDir: URL, name: String, json: String,
                              modified: Date? = nil) throws -> URL {
        let backups = profilesDir.appendingPathComponent("\(name)/sessionstore-backups")
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let file = backups.appendingPathComponent("recovery.jsonlz4")
        try mozLz4Encode(Data(json.utf8)).write(to: file)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
        }
        return file
    }

    private func makeProfilesDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bts-ff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    // MARK: - MozLz4

    func testMozLz4RoundTrip() throws {
        let original = Data(String(repeating: "browser tab search ", count: 500).utf8)
        let decoded = try MozLz4.decode(mozLz4Encode(original))
        XCTAssertEqual(decoded, original)
    }

    func testMozLz4RejectsBadMagic() {
        XCTAssertThrowsError(try MozLz4.decode(Data("definitely-not-mozlz4-data".utf8)))
    }

    // MARK: - session parsing

    func testListsTabsFromLiveWindows() async throws {
        let profiles = try makeProfilesDir()
        try writeProfile(profiles, name: "abc.default", json: """
        {"windows": [
          {"tabs": [
            {"index": 2, "entries": [
              {"url": "https://old.example.com", "title": "Old entry"},
              {"url": "https://developer.mozilla.org", "title": "MDN"}
            ]},
            {"index": 1, "entries": [{"url": "about:newtab", "title": "New Tab"}]},
            {"index": 1, "entries": [{"url": "https://news.ycombinator.com"}]}
          ]},
          {"tabs": [
            {"index": 1, "entries": [{"url": "https://example.org", "title": "Example"}]}
          ]}
        ], "lastSessionState": {"windows": []}}
        """)

        let provider = FirefoxProvider(profilesDirectory: profiles, openInFirefox: { _ in })
        let tabs = try await provider.listTabs()

        XCTAssertEqual(tabs, [
            Tab(browser: .firefox, windowIndex: 1, tabIndex: 1, title: "MDN", url: "https://developer.mozilla.org"),
            Tab(browser: .firefox, windowIndex: 1, tabIndex: 3, title: "", url: "https://news.ycombinator.com"),
            Tab(browser: .firefox, windowIndex: 2, tabIndex: 1, title: "Example", url: "https://example.org"),
        ], "uses the entry selected by index, keeps positional tab numbers, drops about: pages")
    }

    func testFallsBackToLastSessionStateWhenNoWindowsOpen() async throws {
        let profiles = try makeProfilesDir()
        try writeProfile(profiles, name: "abc.default", json: """
        {"windows": [], "lastSessionState": {"windows": [
          {"tabs": [{"index": 1, "entries": [{"url": "https://calendar.google.com", "title": "Calendar"}]}]}
        ]}}
        """)

        let provider = FirefoxProvider(profilesDirectory: profiles, openInFirefox: { _ in })
        let tabs = try await provider.listTabs()
        XCTAssertEqual(tabs.map(\.url), ["https://calendar.google.com"])
    }

    func testPicksMostRecentlyWrittenProfile() async throws {
        let profiles = try makeProfilesDir()
        try writeProfile(profiles, name: "stale.default", json: """
        {"windows": [{"tabs": [{"index": 1, "entries": [{"url": "https://stale.example.com", "title": "Stale"}]}]}]}
        """, modified: Date(timeIntervalSinceNow: -86_400))
        try writeProfile(profiles, name: "active.default", json: """
        {"windows": [{"tabs": [{"index": 1, "entries": [{"url": "https://active.example.com", "title": "Active"}]}]}]}
        """, modified: Date())

        let provider = FirefoxProvider(profilesDirectory: profiles, openInFirefox: { _ in })
        let tabs = try await provider.listTabs()
        XCTAssertEqual(tabs.map(\.url), ["https://active.example.com"])
    }

    func testFallsBackToClosedWindowsWhenEverythingElseIsEmpty() async throws {
        // Real-world state: Firefox running, all windows closed. Live windows
        // empty, lastSessionState holds only an about:home tab (filtered out),
        // and the actual tabs sit in _closedWindows.
        let profiles = try makeProfilesDir()
        try writeProfile(profiles, name: "abc.default", json: """
        {"windows": [],
         "lastSessionState": {"windows": [{"tabs": [{"index": 1, "entries": [{"url": "about:home", "title": "Nieuw tabblad"}]}]}]},
         "_closedWindows": [
           {"tabs": [{"index": 1, "entries": [{"url": "https://beta.structuralcollective.nl/", "title": "Structural Collective"}]}]}
         ]}
        """)

        let provider = FirefoxProvider(profilesDirectory: profiles, openInFirefox: { _ in })
        let tabs = try await provider.listTabs()
        XCTAssertEqual(tabs.map(\.url), ["https://beta.structuralcollective.nl/"])
    }

    func testSessionstoreFileWinsWhenNewerThanRecovery() async throws {
        // Firefox writes sessionstore.jsonlz4 (profile root) when the last
        // window closes; it must win over an older recovery.jsonlz4.
        let profiles = try makeProfilesDir()
        try writeProfile(profiles, name: "abc.default", json: """
        {"windows": [{"tabs": [{"index": 1, "entries": [{"url": "https://old.example.com", "title": "Old"}]}]}]}
        """, modified: Date(timeIntervalSinceNow: -3600))
        let root = profiles.appendingPathComponent("abc.default/sessionstore.jsonlz4")
        try mozLz4Encode(Data("""
        {"windows": [{"tabs": [{"index": 1, "entries": [{"url": "https://closed-session.example.com", "title": "Closed"}]}]}]}
        """.utf8)).write(to: root)

        let provider = FirefoxProvider(profilesDirectory: profiles, openInFirefox: { _ in })
        let tabs = try await provider.listTabs()
        XCTAssertEqual(tabs.map(\.url), ["https://closed-session.example.com"])
    }

    func testMissingProfilesDirectoryYieldsNoTabs() async throws {
        let provider = FirefoxProvider(
            profilesDirectory: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"),
            openInFirefox: { _ in }
        )
        let tabs = try await provider.listTabs()
        XCTAssertEqual(tabs, [])
    }

    // MARK: - focus

    func testFocusOpensURLInFirefox() async throws {
        final class Box: @unchecked Sendable { var url: URL? }
        let box = Box()
        let provider = FirefoxProvider(profilesDirectory: URL(fileURLWithPath: "/tmp"),
                                       openInFirefox: { box.url = $0 })
        let tab = Tab(browser: .firefox, windowIndex: 1, tabIndex: 1,
                      title: "MDN", url: "https://developer.mozilla.org")
        try await provider.focus(tab)
        XCTAssertEqual(box.url?.absoluteString, "https://developer.mozilla.org")
    }
}
