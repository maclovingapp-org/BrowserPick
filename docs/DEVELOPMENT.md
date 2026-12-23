# Working on BrowserPick

## Features

- **Chooser** — appears in ~30 ms, near the pointer, on the active Space (even over full-screen
  apps). Keys 1–9, arrows, Return, Esc, ⌘C / ⌘⇧C (copy clean link), R to remember the choice,
  ⌥-click for private windows, profiles, copy and share. Multiple links open together.
- **Rules** — domains (with wildcards, `www.` and IDN normalisation), URL globs and regexes, source
  app, scheme, port, path, query, time windows. Actions: open in a browser / profile / private
  window, always ask, rewrite then continue, ignore. First match wins; drag to reorder; live
  *Test a link*; shadowed-rule warnings; templates; import/export (`.browserpickrules`).
- **Per-app defaults**, **link cleaning** (tracking parameters, Google/Slack/Outlook/HubSpot/
  Facebook redirect unwrapping — no network), **history** (opt-in, local), **pause** with
  auto-resume, **⌥ override**, drag & drop onto the menu bar icon, Services menu, App Intents.
- **Privacy** — no analytics, no network except the optional Sparkle update check (off by
  default), no TCC permissions. See [docs/PERMISSIONS.md](PERMISSIONS.md).

## Build & install

```bash
brew install xcodegen swiftlint
scripts/install-local.sh
```

See [docs/INSTALL.md](INSTALL.md) (including the Gatekeeper steps for un-notarized builds)
and docs/RELEASING.md.

## Project layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen source of truth (generates `BrowserPick.xcodeproj`) |
| `Packages/BrowserPickCore` | Pure-Swift core: rules engine, cleaning, catalog, storage — with Swift Testing tests |
| `BrowserPick/` | App: `App`, `Chooser`, `MenuBar`, `Settings`, `Onboarding`, `Services`, `DesignSystem`, `Intents`, `Resources` |
| `BrowserPickLauncher/` | Embedded XPC helper for private-window/profile launches |
| `BrowserPickUITests/` | UI tests, opt-in manual verification and performance harness |
| `Config/` | xcconfigs (version, signing), entitlements |
| `scripts/` | `install-local.sh`, `detect-signing.sh`, `make-dmg.sh`, `notarize.sh`, … |
| `docs/` | Architecture, decisions, design, install, permissions, releasing |

## Tests

```bash
(cd Packages/BrowserPickCore && swift test)       # Core (Swift Testing)
xcodebuild -project BrowserPick.xcodeproj -scheme BrowserPick test
```

MIT License.
