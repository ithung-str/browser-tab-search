# Browser Tab Search — Design

**Date:** 2026-07-06
**Status:** Approved

## Summary

A native macOS menu-bar app that, on a global keyboard shortcut, opens a Spotlight-style panel to fuzzy-search all open tabs across running browsers and jump directly to the selected tab.

## Decisions

| Question | Decision |
|---|---|
| Distribution | Personal tool — no sandboxing, no App Store constraints |
| Select action | Jump to the exact existing tab (raise window, focus tab, activate browser) |
| Search scope | Tab title + URL, fuzzy matched. No page-content indexing. |
| Browsers at launch | Safari and Chromium-based (Chrome, Brave, Edge, Arc). Firefox deferred. |
| Stack | Native Swift (SwiftUI + AppKit), menu-bar app, AppleScript under the hood |

## Architecture

Four units with clear boundaries:

### 1. App shell & hotkey

- Menu-bar-only app (`LSUIElement` — no Dock icon).
- Global hotkey registered via the `KeyboardShortcuts` Swift package (default ⌥Space, user-configurable).
- Hotkey toggles a floating, non-activating `NSPanel` with vibrancy blur, centered on the active screen. Dismissed on Esc, Enter (after action), or focus loss.
- Panel content is SwiftUI: search field + results list, ↑↓/Enter keyboard navigation.

### 2. Tab providers (core abstraction)

```swift
protocol TabProvider {
    var browser: Browser { get }
    func isRunning() -> Bool
    func listTabs() async throws -> [Tab]
    func focus(_ tab: Tab) async throws
}
```

- `SafariProvider` — AppleScript against Safari.
- `ChromiumProvider` — AppleScript, parameterized by bundle ID; one implementation covers Chrome, Brave, Edge, Arc.
- Future `FirefoxProvider` (WebExtension + native messaging) slots in behind the same protocol; nothing else changes.

Data model:

```swift
struct Tab {
    let browser: Browser      // which app owns it
    let windowIndex: Int
    let tabIndex: Int
    let title: String
    let url: String
}
```

### 3. AppleScript engine

- Pre-compiled scripts (OSAKit), executed off the main thread.
- **Listing is a single script per browser** returning all windows' tab titles and URLs in one Apple Event round trip — the difference between ~100 ms and multiple seconds with many tabs.
- Focusing sets the target window's active tab index, raises the window, and activates the browser app.
- Script sources live as standalone `.applescript` files in the repo, runnable via `osascript` for manual testing.

### 4. Search engine

- Pure, dependency-free fuzzy matcher over the in-memory tab list.
- Subsequence matching with scoring: prefix bonus, word-boundary bonus, title weighted above URL.
- No persistent index — hundreds of tabs filter in microseconds per keystroke.

## Data flow (stale-while-revalidate)

1. **Launch** → menu-bar icon, hotkey registered, initial snapshot fetched.
2. **Hotkey** → panel appears instantly with the cached snapshot; all providers refresh in parallel in the background (~100–300 ms); results update in place.
3. **Keystroke** → fuzzy matcher re-runs over the in-memory list; re-render.
4. **Enter** → `provider.focus(tab)`; panel hides.
5. **Stale-tab recovery** → if the tab moved/closed since the snapshot: re-list that browser, re-match by URL and focus; if gone entirely, open the URL as a new tab.

## Error handling

- **Browser not running** → provider skipped silently.
- **Automation (TCC) permission missing** → inline row in the panel ("Grant access to control Safari →") deep-linking to System Settings › Privacy & Security › Automation. First launch triggers the standard prompts.
- **AppleScript timeout / hung browser** → keep serving the stale snapshot; dim that browser's rows; never block the UI.
- **Privacy** → Chrome's AppleScript surface includes incognito windows; these are filtered out by default.

## Testing

- Fuzzy matcher and ranking: pure-function unit tests (bulk of the suite).
- Panel/controller logic: tested against a `MockProvider` with canned tabs.
- AppleScript: standalone scripts verified manually via `osascript` against real browsers (many windows, pinned tabs, multiple Chrome profiles).

## Out of scope (for launch)

- Firefox support (needs WebExtension + native messaging host).
- Page-content search.
- Tab management actions (close, move, bookmark).
- Distribution/signing/notarization.
