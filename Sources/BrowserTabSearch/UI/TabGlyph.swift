import SwiftUI

/// SF Symbol stand-ins for well-known services, used until (or instead of) a
/// real favicon is available. Matching is on host/path substrings.
enum TabGlyph {
    static func symbol(forURL urlString: String) -> String {
        let lower = urlString.lowercased()
        let host = URL(string: urlString)?.host?.lowercased() ?? lower

        if lower.hasPrefix("app://") { return "video.fill" }   // desktop call apps
        if host.contains("meet.google") { return "video.fill" }
        if host.contains("calendar.google") { return "calendar" }
        if host.contains("mail.google") || host.hasPrefix("mail.") { return "envelope.fill" }
        if host.contains("docs.google") {
            if lower.contains("/spreadsheets") { return "tablecells.fill" }
            if lower.contains("/presentation") { return "rectangle.on.rectangle.fill" }
            return "doc.text.fill"
        }
        if host.contains("drive.google") { return "externaldrive.fill" }
        if host.contains("gemini.google") || host.contains("claude.ai") || host.contains("chatgpt.com") { return "sparkles" }
        if host.contains("github") { return "chevron.left.forwardslash.chevron.right" }
        if host.contains("slack") { return "bubble.left.and.bubble.right.fill" }
        if host.contains("linkedin") { return "person.crop.square.fill" }
        if host.contains("youtube") || host.contains("vimeo") { return "play.rectangle.fill" }
        if host.contains("notion") { return "note.text" }
        if host.contains("figma") { return "paintbrush.pointed.fill" }
        if host == "localhost" || host.hasPrefix("127.0.0.1") || host.hasPrefix("0.0.0.0") { return "hammer.fill" }
        if lower.hasSuffix(".pdf") || lower.contains(".pdf?") { return "doc.richtext.fill" }
        return "globe"
    }
}

extension Browser {
    /// Small identity dot next to the browser name in each row.
    var dotColor: Color {
        switch self {
        case .safari: .blue
        case .chrome: .yellow
        case .brave: .orange
        case .edge: .teal
        case .arc: .pink
        case .dia: .purple
        case .firefox: .red
        case .app: .green
        }
    }
}
