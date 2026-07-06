import Foundation

/// Detects "you are (probably) in a call here" tabs by URL shape. Browsers
/// expose no is-playing-audio flag over AppleScript, but joined-call URLs are
/// distinctive — e.g. a live Meet is meet.google.com/xxx-yyyy-zzz while the
/// dead landing pages are meet.google.com/landing.
enum CallDetector {
    private static let meetCode = #/meet\.google\.com/[a-z]{3}-[a-z]{4,5}-[a-z]{3}/#

    static func isCall(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        if lower.hasPrefix("app://") { return true }   // synthetic desktop-call-app rows
        if lower.firstMatch(of: meetCode) != nil { return true }
        if lower.contains("teams.microsoft.com"), lower.contains("meetup-join") || lower.contains("/call") { return true }
        if lower.contains("teams.live.com/meet") { return true }
        if lower.contains("zoom.us/j/") || lower.contains("zoom.us/wc/") { return true }
        if lower.contains(".webex.com"), lower.contains("/meet") || lower.contains("/join") { return true }
        if lower.contains("whereby.com/") { return true }
        return false
    }
}
