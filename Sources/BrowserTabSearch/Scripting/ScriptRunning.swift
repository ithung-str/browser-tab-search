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
