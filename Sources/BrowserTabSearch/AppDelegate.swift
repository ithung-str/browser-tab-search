import AppKit
import SwiftUI
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleTabSearch = Self("toggleTabSearch", default: .init(.space, modifiers: [.option]))
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var store: TabStore!
    private var panelController: SearchPanelController!
    private var shortcutWindow: NSWindow?

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        store = TabStore(providers: [
            SafariProvider(),
            ChromiumProvider(browser: .chrome),
            ChromiumProvider(browser: .brave),
            ChromiumProvider(browser: .edge),
            ChromiumProvider(browser: .arc),
            DiaProvider(),
        ])
        panelController = SearchPanelController(store: store)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "magnifyingglass.circle",
            accessibilityDescription: "Browser Tab Search"
        )
        let menu = NSMenu()
        let searchItem = NSMenuItem(title: "Search Tabs", action: #selector(togglePanel), keyEquivalent: "")
        searchItem.target = self
        menu.addItem(searchItem)
        let shortcutItem = NSMenuItem(title: "Set Shortcut…", action: #selector(openShortcutSettings), keyEquivalent: "")
        shortcutItem.target = self
        menu.addItem(shortcutItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        KeyboardShortcuts.onKeyDown(for: .toggleTabSearch) { [weak self] in
            Task { @MainActor [weak self] in
                self?.panelController.toggle()
            }
        }

        Task { await store.refresh() }   // warm the snapshot at launch
    }

    @MainActor @objc private func togglePanel() {
        panelController.toggle()
    }

    @MainActor @objc private func openShortcutSettings() {
        if shortcutWindow == nil {
            let content = Form {
                KeyboardShortcuts.Recorder("Toggle tab search:", name: .toggleTabSearch)
            }
            .padding(20)
            .frame(width: 320)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 320, height: 80),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Shortcut"
            window.contentView = NSHostingView(rootView: content)
            window.isReleasedWhenClosed = false
            shortcutWindow = window
        }
        shortcutWindow?.center()
        NSApp.activate(ignoringOtherApps: true)
        shortcutWindow?.makeKeyAndOrderFront(nil)
    }
}
