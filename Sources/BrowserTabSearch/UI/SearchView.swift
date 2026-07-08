import SwiftUI
import AppKit

struct SearchView: View {
    @ObservedObject var viewModel: SearchViewModel

    var body: some View {
        VStack(spacing: 0) {
            SearchField(viewModel: viewModel)
                .padding(16)

            Divider()

            if !viewModel.permissionIssues.isEmpty {
                PermissionBanner(browsers: viewModel.permissionIssues)
                Divider()
            }

            if viewModel.results.isEmpty {
                if viewModel.showWebSearchRow {
                    WebSearchRow(query: viewModel.query) { viewModel.submit() }
                        .padding(8)
                    Spacer(minLength: 0)
                } else {
                    Text(emptyStateText)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        // Plain VStack + a single index-based identity. The previous
                        // LazyVStack with ForEach(id: \.element) plus an overriding
                        // .id(index) had two conflicting identity schemes, which
                        // poisoned the lazy row cache: the list kept the right row
                        // COUNT but rendered stale row CONTENT as the query changed.
                        VStack(spacing: 2) {
                            ForEach(viewModel.results.indices, id: \.self) { index in
                                TabRow(
                                    row: viewModel.results[index],
                                    isSelected: index == viewModel.selectedIndex,
                                    isStale: viewModel.staleBrowsers.contains(viewModel.results[index].tab.browser),
                                    micActive: viewModel.micActive
                                )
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
    }

    private var emptyStateText: String {
        if !viewModel.query.isEmpty { return "No matches" }
        if viewModel.isLoading { return "Loading tabs…" }
        if !viewModel.permissionIssues.isEmpty { return "Grant Automation access above to see tabs" }
        if !viewModel.staleBrowsers.isEmpty {
            return "Browsers aren't answering — look for a macOS permission prompt. Retrying automatically…"
        }
        return "No open tabs found"
    }
}

private struct TabRow: View {
    let row: ResultRow
    let isSelected: Bool
    let isStale: Bool
    let micActive: Bool

    private var tab: Tab { row.tab }

    var body: some View {
        HStack(spacing: 10) {
            FaviconOrGlyph(url: tab.url)

            VStack(alignment: .leading, spacing: 2) {
                Text(tab.title.isEmpty ? tab.url : tab.title)
                    .lineLimit(1)
                Text(tab.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if CallDetector.isCall(tab.url) {
                HStack(spacing: 3) {
                    Image(systemName: "video.fill")
                    Text(micActive ? "live" : "call")
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.green.opacity(0.15), in: Capsule())
            }
            if row.count > 1 {
                Text("×\(row.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
            Circle()
                .fill(tab.browser.dotColor)
                .frame(width: 7, height: 7)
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

private struct WebSearchRow: View {
    let query: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text("Search the web for “\(query)”")
                    .lineLimit(1)
                Text("Opens in your default browser")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text("↩")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
    }
}

private struct FaviconOrGlyph: View {
    let url: String
    @State private var favicon: NSImage?

    var body: some View {
        Group {
            if let favicon {
                Image(nsImage: favicon)
                    .resizable()
                    .interpolation(.high)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: TabGlyph.symbol(forURL: url))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 18, height: 18)
        .task(id: url) {
            favicon = await FaviconStore.shared.image(forURL: url)
        }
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
