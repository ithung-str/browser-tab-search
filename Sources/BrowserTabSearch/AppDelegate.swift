import AppKit
import SwiftUI
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleTabSearch = Self("toggleTabSearch", default: .init(.space, modifiers: [.option]))
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var store: TabStore!
    private var panelController: SearchPanelController!
    private var shortcutWindow: NSWindow?
    private var permissionsWindow: NSWindow?
    private var permissionsMenuItem: NSMenuItem!
    private let permissionChecker = AutomationPermission.live
    @MainActor private lazy var permissionsViewModel = PermissionsViewModel(checker: permissionChecker)

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Accessory apps have no menu bar, but key equivalents (⌘A/⌘C/⌘V/⌘X/⌘Z)
        // still route through NSApp.mainMenu — without this, they do nothing in
        // the search field.
        NSApp.mainMenu = Self.makeMainMenu()

        store = TabStore(providers: [
            SafariProvider(),
            ChromiumProvider(browser: .chrome),
            ChromiumProvider(browser: .brave),
            ChromiumProvider(browser: .edge),
            ChromiumProvider(browser: .arc),
            DiaProvider(),
            FirefoxProvider(),
            CallAppProvider(),
        ])
        panelController = SearchPanelController(store: store)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "magnifyingglass.circle",
            accessibilityDescription: "Browser Tab Search"
        )
        let menu = NSMenu()
        menu.delegate = self   // refresh the warning indicator each time the menu opens
        let searchItem = NSMenuItem(title: "Search Tabs", action: #selector(togglePanel), keyEquivalent: "")
        searchItem.target = self
        menu.addItem(searchItem)
        let shortcutItem = NSMenuItem(title: "Set Shortcut…", action: #selector(openShortcutSettings), keyEquivalent: "")
        shortcutItem.target = self
        menu.addItem(shortcutItem)
        permissionsMenuItem = NSMenuItem(title: "Permissions…", action: #selector(openPermissions), keyEquivalent: "")
        permissionsMenuItem.target = self
        menu.addItem(permissionsMenuItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        KeyboardShortcuts.onKeyDown(for: .toggleTabSearch) { [weak self] in
            Task { @MainActor [weak self] in
                self?.panelController.toggle()
            }
        }

        // Track permission health alongside tab refreshes: wrap the update hook
        // the panel controller just installed (it must run first), and let the
        // permissions window's own polling drive the same indicator.
        let panelUpdate = store.onUpdate
        store.onUpdate = { [weak self] in
            panelUpdate?()
            self?.updatePermissionIndicator()
        }
        permissionsViewModel.onStatusChange = { [weak self] in
            self?.updatePermissionIndicator()
        }
        updatePermissionIndicator()

        Task { await store.refresh() }   // warm the snapshot at launch
    }

    /// ⚠️ on the Permissions… item and a warning menu-bar icon whenever a
    /// running browser is denied/unasked or the last refresh hit a permission
    /// error. Browsers that aren't running are unknowable and never warn.
    @MainActor private func updatePermissionIndicator() {
        let statuses = AutomationPermission.scriptableBrowsers.map { permissionChecker.status(for: $0) }
        let warn = AutomationPermission.needsWarning(
            statuses: statuses, permissionIssues: store.permissionIssues)
        permissionsMenuItem.title = warn ? "⚠️ Permissions…" : "Permissions…"
        let symbol = warn ? "exclamationmark.magnifyingglass" : "magnifyingglass.circle"
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Browser Tab Search")
            ?? NSImage(systemSymbolName: warn ? "exclamationmark.triangle" : "magnifyingglass.circle",
                       accessibilityDescription: "Browser Tab Search")
    }

    @MainActor func menuWillOpen(_ menu: NSMenu) {
        updatePermissionIndicator()
    }

    @MainActor @objc private func openPermissions() {
        if permissionsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 320),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Permissions"
            window.contentView = NSHostingView(rootView: PermissionsView(viewModel: permissionsViewModel))
            window.isReleasedWhenClosed = false
            permissionsWindow = window
        }
        permissionsWindow?.center()
        NSApp.activate(ignoringOtherApps: true)
        permissionsWindow?.makeKeyAndOrderFront(nil)
    }

    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Quit Browser Tab Search",
                                   action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        edit.addItem(NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"))
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)

        return main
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
