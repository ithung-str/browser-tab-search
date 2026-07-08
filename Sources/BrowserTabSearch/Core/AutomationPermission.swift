import AppKit
import ApplicationServices

/// Automation (Apple Events) permission, per scriptable browser — the only
/// permission this app needs. Ad-hoc re-signing resets TCC grants on every
/// rebuild, so "why is my list empty?" is usually answered here. OS calls are
/// injected so the mapping and aggregation logic is unit-testable; `.live`
/// wires the real AppleEvents/NSWorkspace implementations.
struct AutomationPermission: Sendable {
    enum Status: Equatable, Sendable {
        case granted
        case denied            // user said no — only System Settings can undo it
        case notDetermined     // macOS hasn't asked yet; a prompt will appear
        case browserNotRunning // unknowable: AE permission can't be checked while closed
        case notInstalled
    }

    /// Browsers reached via AppleScript. Firefox (session files read from disk)
    /// and call apps (plain activation) need no permission.
    static let scriptableBrowsers: [Browser] = [.safari, .chrome, .brave, .edge, .arc, .dia]

    var isInstalled: @Sendable (String) -> Bool
    var isRunning: @Sendable (String) -> Bool
    /// (bundleID, askUserIfNeeded) -> OSStatus from AEDeterminePermissionToAutomateTarget.
    var determine: @Sendable (String, Bool) -> OSStatus
    /// Launch the app (without activating it); true once it is running.
    var launch: @Sendable (String) async -> Bool

    /// Silent check — never triggers the consent prompt.
    func status(for browser: Browser) -> Status {
        guard isInstalled(browser.bundleID) else { return .notInstalled }
        guard isRunning(browser.bundleID) else { return .browserNotRunning }
        return Self.map(determine(browser.bundleID, false))
    }

    /// Trigger the real macOS consent prompt, launching the browser first if
    /// needed (the prompt can only appear for a running target).
    func request(for browser: Browser) async -> Status {
        guard isInstalled(browser.bundleID) else { return .notInstalled }
        if !isRunning(browser.bundleID) {
            guard await launch(browser.bundleID) else { return .browserNotRunning }
        }
        return Self.map(determine(browser.bundleID, true))
    }

    static func needsWarning(statuses: [Status], permissionIssues: [Browser]) -> Bool {
        !permissionIssues.isEmpty
            || statuses.contains(.denied)
            || statuses.contains(.notDetermined)
    }

    private static func map(_ code: OSStatus) -> Status {
        switch Int(code) {
        case 0: .granted
        case -1743: .denied            // errAEEventNotPermitted
        case -1744: .notDetermined     // errAEEventWouldRequireUserConsent
        case -600: .browserNotRunning  // procNotFound
        // Conservative: an unexpected AE error surfaces the settings path
        // rather than silently passing as granted.
        default: .denied
        }
    }
}

extension AutomationPermission {
    static let live = AutomationPermission(
        isInstalled: { bundleID in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
        },
        isRunning: { bundleID in
            !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        },
        determine: { bundleID, ask in
            let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
            return AEDeterminePermissionToAutomateTarget(
                target.aeDesc, typeWildCard, typeWildCard, ask)
        },
        launch: { bundleID in
            guard let url = NSWorkspace.shared
                .urlForApplication(withBundleIdentifier: bundleID) else { return false }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false   // grant flow shouldn't steal focus
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            } catch {
                return false
            }
            // openApplication returning isn't "ready for Apple Events" — poll briefly.
            for _ in 0..<20 {
                if !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
                    return true
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            return false
        }
    )
}
