# BrowserPick architecture

BrowserPick is a default-browser proxy: macOS hands it every `http`/`https` link, and it either
shows a chooser or silently applies a rule. This document describes how the pieces fit, why
they are shaped the way they are, and how performance is measured.

## Targets

| Target | Kind | Sandbox | Purpose |
|---|---|---|---|
| `BrowserPickCore` (`Packages/BrowserPickCore`) | SPM library | — | Pure Swift, Foundation only: rule model, rules engine, shadowing detection, routing decisions, URL cleaning, browser catalog, launch planning & validation, profile parsing, storage/migrations, history. 97 %+ line coverage. |
| `BrowserPick` | App (`LSUIElement`) | **On** | AppKit lifecycle, SwiftUI views, services. |
| `BrowserPickLauncher.xpc` | Embedded XPC service | **Off** (see below) | Launches a known browser with its private-window/profile flags. |
| `BrowserPickUITests` | XCUITest | — | UI tests, opt-in manual verification (`BP_MANUAL=1`) and performance harness (`BP_PERF=1`). |

`project.yml` (XcodeGen) is the single source of truth; `BrowserPick.xcodeproj` is generated and
committed for convenience. Versions live only in `Config/Version.xcconfig`.

## Link flow

```
Any app ──(Apple Event 'GURL')──▶ AppDelegate.application(_:open:)
                                    │  reads sender PID (keySenderPIDAttr) + NSEvent.modifierFlags *now*
                                    ▼
                                 LinkRouter.receive
                                    │  normalise (.webloc → URL, .html files) → optional URLCleaner
                                    │  chooser already open? → append to its stack
                                    ▼
                         LinkDecider.decide (Core, pure)
         ┌──────────────────────────┼───────────────────────────┐
     .open(url, target)       .showChooser(url, reason)     .block
         │                          │                           │
   BrowserLauncher            ChooserController.present      HUD note
   ├─ plain: NSWorkspace.open(urls, withApplicationAt:)
   └─ flags: LauncherClient ─XPC─▶ BrowserPickLauncher.xpc ─▶ NSWorkspace.openApplication(arguments:)
```

* Modes: *Ask every time* (always chooser), *Use rules*, *Pause* (fallback browser; optional
  auto-resume via a one-shot `DispatchWorkItem`, not a timer).
* Rules are evaluated top-to-bottom; the first terminal match wins. `rewrite` rules transform the
  link and evaluation continues. Missing browsers and BrowserPick itself are never targets — the
  chooser is shown with an explanation instead (loop guard).

## The chooser

* `ChooserPanel` — `NSPanel` subclass: `.nonactivatingPanel`, `.floating`, `canBecomeKey`,
  `hidesOnDeactivate = false`, collection behaviour `.canJoinAllSpaces + .fullScreenAuxiliary +
  .transient + .ignoresCycle` (active Space, above full-screen apps, out of ⌘`).
* Created **once at launch** and pre-warmed (laid out with sample content); presenting is
  "update model → position → `orderFrontRegardless` + `makeKey`". The SwiftUI hierarchy stays alive
  while hidden.
* Keys are intercepted in `sendEvent(_:)` before SwiftUI so shortcuts behave identically regardless
  of focus. The panel grows downward (top edge anchored) when sections expand.
* SwiftUI content: one `GlassEffectContainer` holding the main glass surface and, when a browser's
  options are shown, a second glass card that morphs out via `glassEffectID`.

## Services (app target)

| Service | Responsibility |
|---|---|
| `AppSettings` | `@Observable` preferences over `UserDefaults`, migrated by `Core.SettingsMigrator`. |
| `RulesRepository` | Owns rules, keeps a compiled `RulesEngine` + conflict map in sync, writes `rules.json` atomically on a background actor. |
| `BrowserDiscovery` | LaunchServices discovery + curated catalog, user order/labels/visibility, icons rasterised once at 64 pt@2x. Refreshes on activation, app launch/quit notifications and a `DispatchSource` watch of `/Applications`. No polling. |
| `DefaultBrowserService` | Status, `setDefaultApplication`, restore previous default, optional `.html` handling. |
| `SourceAppResolver` | Sender PID → `NSRunningApplication` (best effort, no permission). |
| `ProfileService` | Opt-in, per browser: security-scoped bookmark to the browser's settings folder chosen in an Open panel; reads `Local State` / `profiles.ini` off the main thread. |
| `BrowserLauncher` / `LauncherClient` | Hands URLs to browsers; flag launches go through the XPC helper. |
| `LoginItemService` | `SMAppService.mainApp`. |
| `UpdaterService` | Sparkle 2, started after launch, automatic checks off by default. |
| `HistoryRepository` | Opt-in JSON ring buffer (200 entries), never touched when history is off. |
| `HUD` | Tiny glass message near the menu bar icon (instead of notifications). |

## Why an XPC helper (the one unsandboxed component)

App Sandbox strips command-line arguments from applications a sandboxed process launches — both
`NSWorkspace.OpenConfiguration.arguments` and `/usr/bin/open --args` (the child inherits the
sandbox) were tested: Chrome received a bare relaunch and opened an empty window. Private windows
(`--incognito`, `--inprivate`, `--private-window`) and profiles (`--profile-directory=`, `-P`) need
those arguments. Options considered:

1. Drop the sandbox for the whole app — rejected (spec: last resort).
2. Apple Events to each browser — needs the Automation TCC permission, Firefox has no scripting
   dictionary, and Chrome's cannot choose a profile.
3. **Embedded unsandboxed XPC service** (the same pattern Sparkle uses for its installer) — chosen.

`BrowserPickLauncher.xpc` exposes one method. It resolves the bundle identifier from the given app
path itself and accepts the launch only if `Core.LaunchValidator` approves: a browser from the
curated catalog, only that browser's own private/profile flags (profile names restricted to
`[A-Za-z0-9 _.-]`, ≤ 64 chars), and only `http(s)` URLs. An app-embedded XPC service is reachable
only by its containing app. Everything else — rules, UI, storage — stays in the sandboxed app.

## Sandbox & entitlements

`Config/BrowserPick.entitlements` (Developer ID / Apple Development builds):

* `app-sandbox`
* `files.user-selected.read-write` — Open/Save panels (rules import/export, profile folders)
* `files.bookmarks.app-scope` — remember the chosen profile folder
* `temporary-exception.mach-lookup.global-name` — `$(PRODUCT_BUNDLE_IDENTIFIER)-spks/-spki` for
  Sparkle's installer XPC services

No network entitlement: Sparkle's Downloader XPC service performs the (optional) update check.
`Config/BrowserPick-AdHoc.entitlements` adds `cs.disable-library-validation` **only for ad-hoc
builds**: without a Team ID, hardened-runtime library validation refuses to load the embedded
`Sparkle.framework` ("different Team IDs").

## Storage

* `~/Library/Containers/com.macloving.browserpick/Data/Library/Application Support/BrowserPick/rules.json`
  — `{ "schemaVersion": 1, "rules": [...] }`, written atomically; schema 0 (bare array) migrates;
  newer schemas are left untouched and reported.
* `history.json` next to it (only when history is enabled).
* Preferences in the container's `UserDefaults`; versioned by `settingsSchemaVersion`.
* Export format: `.browserpickrules` (`com.macloving.browserpick.rules`, conforms to `public.json`).

## Performance

Targets from the brief and how each is met:

| Target | Mechanism |
|---|---|
| Idle < 40 MB, 0 % CPU | Menu bar agent; Settings/Onboarding windows created lazily and released on close; popover rebuilt on demand; no timers or polling — everything is event-driven. |
| URL → chooser < 100 ms (resident) | Pre-warmed panel + hierarchy; rules pre-compiled; icons pre-rasterised. |
| Cold launch | When launched *by* a link, the chooser is shown before Sparkle, the status item, folder watchers, Services and LaunchServices registration are set up. |
| Choice → hand-off < 50 ms | Single `NSWorkspace` call (or one XPC message). |
| 500 rules < 1 ms | Linear scan over pre-compiled matchers; one host normalisation per link. |

Measure it yourself:

```bash
# In-app timings (arrival → visible, choice → hand-off, launch stages):
/usr/bin/log stream --predicate 'subsystem == "com.macloving.browserpick" AND category == "perf"'
# Drive the installed app (cold + 10 resident samples + one choice):
TEST_RUNNER_BP_PERF=1 xcodebuild -project BrowserPick.xcodeproj -scheme BrowserPick \
  -only-testing:BrowserPickUITests/PerformanceHarnessTests test
# Rules benchmark:
cd Packages/BrowserPickCore && swift test -c release --filter PerformanceTests
```

`os_signpost` intervals ("Launch", "Route links", "Open in browser", "Browser discovery") appear in
Instruments' Points of Interest track.
