import AppKit
import SwiftUI

/// The Permissions window: one row per installed scriptable browser with its
/// Automation status and the action that actually fixes it. Statuses re-poll
/// while the window is open so rows flip to ✓ the moment access is granted.
@MainActor
final class PermissionsViewModel: ObservableObject {
    struct Row: Identifiable {
        let browser: Browser
        let status: AutomationPermission.Status
        var id: String { browser.rawValue }
    }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var requesting: Set<Browser> = []

    private let checker: AutomationPermission
    private var pollTask: Task<Void, Never>?
    /// Fires after every poll so the menu-bar warning can track the same state.
    var onStatusChange: (() -> Void)?

    init(checker: AutomationPermission = .live) {
        self.checker = checker
        reload()
    }

    func reload() {
        rows = AutomationPermission.scriptableBrowsers
            .map { Row(browser: $0, status: checker.status(for: $0)) }
            .filter { $0.status != .notInstalled }
        onStatusChange?()
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self?.reload()
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func request(_ browser: Browser) {
        guard !requesting.contains(browser) else { return }
        requesting.insert(browser)
        let checker = self.checker
        Task { [weak self] in
            // The consent prompt blocks the AE call until answered; keep it off
            // the main actor so the window stays responsive.
            _ = await Task.detached { await checker.request(for: browser) }.value
            self?.requesting.remove(browser)
            self?.reload()
        }
    }

    static func openSystemSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
        NSWorkspace.shared.open(url)
    }
}

struct PermissionsView: View {
    @ObservedObject var viewModel: PermissionsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Browser Tab Search reads tabs via Automation (Apple Events). Grant access per browser below.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 4) {
                ForEach(viewModel.rows) { row in
                    PermissionRow(
                        row: row,
                        isRequesting: viewModel.requesting.contains(row.browser),
                        onRequest: { viewModel.request(row.browser) }
                    )
                }
            }

            Divider()

            // Sources that need no grant — listed so nobody hunts for them.
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.secondary)
                Text("Firefox (read from disk) and call apps (Teams, Zoom, FaceTime) need no permission.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Open System Settings") { PermissionsViewModel.openSystemSettings() }
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { viewModel.reload(); viewModel.startPolling() }
        .onDisappear { viewModel.stopPolling() }
    }
}

private struct PermissionRow: View {
    let row: PermissionsViewModel.Row
    let isRequesting: Bool
    let onRequest: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            appIcon
                .frame(width: 22, height: 22)
            Text(row.browser.appName)
            Spacer()
            statusChip
            actionButton
        }
        .padding(.vertical, 3)
    }

    private var appIcon: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: row.browser.bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
            } else {
                Image(systemName: "app")
            }
        }
    }

    @ViewBuilder private var statusChip: some View {
        switch row.status {
        case .granted:
            chip("Granted", systemImage: "checkmark.circle.fill", color: .green)
        case .denied:
            chip("Denied", systemImage: "xmark.circle.fill", color: .red)
        case .notDetermined:
            chip("Not asked", systemImage: "questionmark.circle.fill", color: .orange)
        case .browserNotRunning:
            chip("Not running", systemImage: "minus.circle", color: .secondary)
        case .notInstalled:
            EmptyView()   // filtered out upstream
        }
    }

    @ViewBuilder private var actionButton: some View {
        switch row.status {
        case .notDetermined, .browserNotRunning:
            Button(action: onRequest) {
                if isRequesting {
                    Text("Requesting…")
                } else {
                    Text("Request")
                }
            }
            .disabled(isRequesting)
            .help(row.status == .browserNotRunning
                  ? "Launches \(row.browser.appName) in the background, then shows the macOS consent prompt"
                  : "Shows the macOS consent prompt")
        case .denied:
            Button("Open System Settings") { PermissionsViewModel.openSystemSettings() }
                .help("macOS never re-asks after a deny — flip the toggle in System Settings")
        case .granted, .notInstalled:
            EmptyView()
        }
    }

    private func chip(_ label: String, systemImage: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
            Text(label)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.12), in: Capsule())
    }
}
