import AppKit

/// Surfaces desktop call apps (Teams, Zoom, FaceTime) as synthetic rows —
/// a Teams call is often not a browser tab at all. Each running call app
/// becomes one row whose URL is app://<bundle-id>; Enter activates the app.
struct CallAppProvider: TabProvider {
    struct CallApp: Sendable {
        let name: String
        let bundleID: String
    }

    static let knownApps: [CallApp] = [
        CallApp(name: "Microsoft Teams", bundleID: "com.microsoft.teams2"),
        CallApp(name: "Microsoft Teams", bundleID: "com.microsoft.teams"),
        CallApp(name: "Zoom", bundleID: "us.zoom.xos"),
        CallApp(name: "FaceTime", bundleID: "com.apple.FaceTime"),
    ]

    let browser = Browser.app
    let apps: [CallApp]
    let isAppRunning: @Sendable (String) -> Bool
    let activate: @Sendable (String) -> Void

    init(
        apps: [CallApp] = CallAppProvider.knownApps,
        isAppRunning: @escaping @Sendable (String) -> Bool = { bundleID in
            !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        },
        activate: @escaping @Sendable (String) -> Void = { bundleID in
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .first?.activate()
        }
    ) {
        self.apps = apps
        self.isAppRunning = isAppRunning
        self.activate = activate
    }

    func isRunning() -> Bool {
        apps.contains { isAppRunning($0.bundleID) }
    }

    func listTabs() async throws -> [Tab] {
        var seenNames = Set<String>()   // new + classic Teams may both be running
        return apps
            .filter { isAppRunning($0.bundleID) && seenNames.insert($0.name).inserted }
            .enumerated()
            .map { index, app in
                Tab(browser: .app, windowIndex: index + 1, tabIndex: 1,
                    title: "\(app.name) — app", url: "app://\(app.bundleID)")
            }
    }

    func focus(_ tab: Tab) async throws {
        let bundleID = String(tab.url.dropFirst("app://".count))
        activate(bundleID)
    }
}
