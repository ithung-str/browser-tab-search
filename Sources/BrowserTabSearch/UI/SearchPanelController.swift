import AppKit
import SwiftUI

@MainActor
final class SearchPanelController {
    private let panel: SearchPanel
    private let store: TabStore
    private let viewModel = SearchViewModel()
    private var keyMonitor: Any?

    init(store: TabStore) {
        self.store = store
        let hosting = NSHostingView(rootView: SearchView(viewModel: viewModel))
        self.panel = SearchPanel(contentView: hosting)

        viewModel.onSubmit = { [weak self] tab in
            guard let self else { return }
            self.hide()
            Task { await self.store.focus(tab) }
        }
        viewModel.onSearch = { [weak self] query in
            self?.hide()
            NSWorkspace.shared.open(WebSearch.url(for: query))
        }
        viewModel.onDismiss = { [weak self] in self?.hide() }
        store.onUpdate = { [weak self] in
            guard let self else { return }
            self.viewModel.setTabs(self.store.tabs)
            self.viewModel.permissionIssues = self.store.permissionIssues
            self.viewModel.staleBrowsers = self.store.staleBrowsers
            self.viewModel.isLoading = false
        }

        // Cmd+Return → always web-search. An unbound Cmd+key combo never reaches
        // the field editor as insertNewline:, so catch it before dispatch.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            let isReturn = event.keyCode == 36 || event.keyCode == 76   // Return, numpad Enter
            if isReturn && event.modifierFlags.contains(.command) {
                self.viewModel.submitWebSearch()
                return nil   // consume; don't also insert a newline
            }
            return event
        }
    }

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    func toggle() {
        panel.isVisible ? hide() : show()
    }

    func show() {
        viewModel.micActive = MicMonitor.isMicInUse()
        viewModel.query = ""
        viewModel.setTabs(store.tabs)          // instant: last snapshot
        viewModel.isLoading = store.tabs.isEmpty   // show "Loading…" only when we have nothing cached
        viewModel.showCount += 1               // refocus the text field
        positionPanel()
        // Accessory (menu-bar) apps aren't frontmost, and a non-activating panel
        // won't bring us forward — without this, keystrokes never reach the search
        // field. Activate explicitly so typing works, Spotlight-style.
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        Task { await store.refresh() }         // revalidate in background
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func positionPanel() {
        guard let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let x = frame.midX - panel.frame.width / 2
        let y = frame.midY - panel.frame.height / 2 + frame.height * 0.12  // slightly above center, like Spotlight
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
