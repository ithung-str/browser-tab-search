# Browser Tab Search

A Spotlight-style launcher for every open browser tab on your Mac. Hit a global
hotkey, type a few letters, press Enter — you jump straight to the tab, no matter
which browser or window it lives in.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange)

## Why

Once you have a few dozen tabs across Safari, Chrome and something else, "where
did that tab go?" becomes a real tax — especially finding a **live video call**
buried under duplicate landing pages. This tool makes that a two-keystroke
operation.

## Features

- **One search across every browser** — Safari, Chrome (and Brave, Edge, Arc),
  [Dia](https://www.diabrowser.com/), and Firefox, plus desktop call apps
  (Teams, Zoom, FaceTime).
- **Jump to the exact tab** — raises the right window and focuses the tab.
- **Fast, predictable matching** — whitespace-separated substring search over
  title and URL, order-independent (`drive google` finds *Google Drive*), and
  diacritic-insensitive (`cafe` finds *Café*).
- **Live-call rescue** — a joined Meet/Teams/Zoom/Webex call is detected by its
  URL, pinned to the top with a green **live** / **call** chip, and matched by
  the literal word `call`. If the mic is active (via CoreAudio), it's marked
  *live*. Teams running as a desktop app shows up too.
- **A readable list** — real favicons (cached), SF Symbol fallbacks for known
  services, a colored per-browser dot, and duplicate tabs collapsed into one row
  with a `×N` badge.
- **Learns your habits** — tabs you jump to often float to the top of the empty
  search.
- **Stays out of the way** — menu-bar only (no Dock icon), instant to summon,
  dismisses on Escape or focus loss.

## Install

### From the DMG

1. Download / build `BrowserTabSearch.dmg` and drag the app to **Applications**.
2. First launch is blocked because the app isn't notarized. Open **System
   Settings → Privacy & Security**, scroll to the message about
   *BrowserTabSearch*, and click **Open Anyway** (or right-click the app → Open).
   This is a one-time step.
3. On first use macOS asks permission to control each browser (**Automation**
   prompts) — click **OK/Allow**. Tabs appear as soon as access is granted; the
   app keeps retrying on its own until then.

### Build from source

Requires a full **Xcode** install (the `KeyboardShortcuts` dependency uses a
macro that needs Xcode's toolchain, not just the Command Line Tools):

```sh
# run the app directly
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run

# or build a double-clickable .app
./scripts/make-app.sh          # → build/BrowserTabSearch.app

# or build a shareable disk image
./scripts/make-dmg.sh          # → build/BrowserTabSearch.dmg
```

## Usage

- **⌥Space** (Option-Space) opens the search panel; press it again or **Esc** to
  close. Rebind it from the menu-bar icon → **Set Shortcut…**
- Type to filter, **↑/↓** to move, **Enter** to jump, or click a row.
- Standard **⌘A / ⌘C / ⌘V / ⌘X / ⌘Z** work in the search field.

## How it works

Each browser is a `TabProvider` behind one protocol, so the UI is browser-agnostic:

| Browser | Mechanism |
|---|---|
| Safari, Chrome/Brave/Edge/Arc | AppleScript (one round-trip lists every window's tabs) |
| Dia | AppleScript via Dia's own scripting dictionary |
| Firefox | reads the session-store file (`recovery.jsonlz4`); no AppleScript exists |
| Teams / Zoom / FaceTime | shown as rows when running; Enter activates the app |

An `@MainActor` store refreshes all providers concurrently with a
stale-while-revalidate strategy (a hung or briefly-empty browser keeps its last
snapshot rather than blanking the list). A pure `FuzzyMatcher` ranks results;
the SwiftUI panel lives in a non-activating `NSPanel`.

## Notes & limitations

- **Not notarized.** Ad-hoc signed, so recipients need the one-time *Open Anyway*
  step above. Distribution without it needs an Apple Developer ID + notarization.
- **Chrome must be installed** for the Chromium family to list — the shared
  script borrows Chrome's scripting dictionary. Safari/Dia/Firefox don't need it.
- **Firefox** lists from the session store, which Firefox rewrites within ~15s of
  a tab change, so its list can lag slightly; and Firefox exposes no way to focus
  a specific tab, so selecting a Firefox result opens its URL instead.
- **Recency** isn't available from browsers, so "your usual tabs first" is
  approximated from how often you actually jump to each tab (stored locally in
  `~/Library/Application Support/BrowserTabSearch/`).
- Favicons are fetched by hostname from Google's favicon service and cached
  locally; nothing else leaves your machine.

## Development

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

The suite is hermetic (browser interactions are mocked). If a refresh ever
misbehaves, the app writes a per-browser outcome trace to `/tmp/bts-refresh.log`.

## License

MIT — see [LICENSE](LICENSE).
