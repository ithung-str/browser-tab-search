enum Browser: String, CaseIterable, Sendable {
    case safari, chrome, brave, edge, arc, dia, firefox

    var appName: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .brave: "Brave Browser"
        case .edge: "Microsoft Edge"
        case .arc: "Arc"
        case .dia: "Dia"
        case .firefox: "Firefox"
        }
    }

    var bundleID: String {
        switch self {
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .brave: "com.brave.Browser"
        case .edge: "com.microsoft.edgemac"
        case .arc: "company.thebrowser.Browser"
        case .dia: "company.thebrowser.dia"
        case .firefox: "org.mozilla.firefox"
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
