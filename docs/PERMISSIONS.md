# Permissions & privacy

BrowserPick's core functionality triggers **no macOS permission (TCC) prompt**.

## What it uses (no prompt, but disclosed)

| Capability | How | Where to undo |
|---|---|---|
| Default web browser | `NSWorkspace.setDefaultApplication(at:toOpenURLsWithScheme:)`. macOS shows its own confirmation — click **Use "BrowserPick"**. | System Settings › Desktop & Dock › Default web browser, or About › Restore Previous Default Browser |
| Launch at login | `SMAppService.mainApp` | System Settings › General › Login Items |
| Opening apps | `NSWorkspace.open(_:withApplicationAt:)` — the same mechanism Finder uses. BrowserPick can't see what happens inside the browser. | — |
| Source app of a link | Reads the sender PID attribute of the Apple Event that delivered the link. No permission involved. | — |

## What it never uses

Accessibility, Screen Recording, Input Monitoring, Full Disk Access, Camera, Microphone, Location,
Contacts, Calendar, Photos, Bluetooth, Local Network, Automation (Apple Events to other apps), any
browser's history, clipboard monitoring (the clipboard is read only when you choose *Open Copied
Link…*), and any network connection other than the optional update check.

## Optional features

| Feature | Default | What happens when enabled | Prompt? |
|---|---|---|---|
| Browser profiles (Chromium, Firefox family) | Off, per browser | You pick the browser's settings folder in a standard Open panel; BrowserPick stores a read-only security-scoped bookmark and reads only `Local State` / `profiles.ini` (profile names and colours). Revoke in Settings › Browsers or Privacy. | No system prompt — just the Open panel |
| Automatic update check | Off | Sparkle's Downloader XPC service fetches the appcast about once a day, sending the app version and macOS version. | No |
| History | Off | Last 200 links stored locally in the sandbox container; purge after 24 h / 7 d / 30 d; *Clear* and *Delete All Local Data*. | No |
| Link cleaning | Off | Pure string processing of the link — nothing is fetched. | No |
| Handle local HTML files | Off | Sets BrowserPick as the handler for `.html`; turning it off restores the previous handler. | No |
| Private windows | Per click | Launched through the embedded `BrowserPickLauncher.xpc` with the browser's own flag. | No |

**Not offered:** Safari private windows. Safari only supports this via GUI scripting (System Events),
which requires Accessibility — BrowserPick never asks for it. Notifications are never requested;
status messages use an in-app HUD.

## Entitlements

See `docs/ARCHITECTURE.md › Sandbox & entitlements`. In short: App Sandbox on; user-selected
files (read/write) for Open/Save panels; app-scoped bookmarks; Sparkle's two mach-lookup
exceptions; `disable-library-validation` in ad-hoc builds only. The embedded launcher helper is
the only unsandboxed code and only launches catalog browsers with allow-listed flags.

## Network

The app process has no network entitlement. The only network traffic BrowserPick can cause is
Sparkle's appcast/update download, performed by Sparkle's Downloader XPC service, and only when
the user has turned on automatic checks or clicks *Check for Updates…*. No analytics, telemetry,
favicons or page titles are ever fetched.
