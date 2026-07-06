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
                Text(emptyStateText)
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

    private var emptyStateText: String {
        if !viewModel.query.isEmpty { return "No matches" }
        if viewModel.isLoading { return "Loading tabs…" }
        if !viewModel.permissionIssues.isEmpty { return "Grant Automation access above to see tabs" }
        return "No open tabs found"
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
