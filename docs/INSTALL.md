# Installing BrowserPick

## From a disk image

1. **Drag BrowserPick to Applications** in the disk image window.
2. **Double-click it.** If macOS says *"BrowserPick" Not Opened — Apple could not verify…*, click **Done** (not *Move to Trash*).
3. Open **System Settings › Privacy & Security**, scroll to **Security**, find *"BrowserPick" was blocked to protect your Mac* and click **Open Anyway**.
4. **Authenticate** with Touch ID or your password and click **Open Anyway** again.
5. *Terminal alternative:*

   ```bash
   xattr -dr com.apple.quarantine /Applications/BrowserPick.app
   ```

**Why this happens:** this build is signed locally (ad-hoc or Apple Development), not notarized by
Apple, so Gatekeeper asks once. Builds signed with a Developer ID and notarized by
`scripts/release.sh` skip steps 2–4; onboarding hides its Gatekeeper page automatically for them.

The same guide ships inside the DMG as `READ-ME-FIRST.html` and appears as page 5 of onboarding
(with a *Copy Terminal Command* button).

## From source

Requirements: Apple silicon Mac, macOS 26+, Xcode 26+, Homebrew.

```bash
brew install xcodegen swiftlint
scripts/install-local.sh
```

`install-local.sh` picks the best signing identity available (`scripts/detect-signing.sh` — your
Xcode "Apple Development" certificate if you have one), builds Release, replaces
`/Applications/BrowserPick.app` (quitting a running copy), unregisters every other copy
(build folders, DMGs) so links always reach the installed app, and launches it. Run it again
after every change to update the installed app in place. A locally built copy is not quarantined, so Gatekeeper doesn't ask.

## First launch

Onboarding walks through: making BrowserPick the default browser (macOS asks you to confirm — click
**Use "BrowserPick"**), what BrowserPick can and cannot access, choosing browsers, an optional work
domain rule, launch at login and update checks. Re-run it any time from Settings › About › Show
Welcome Guide.

## Uninstalling

Settings › About › **Uninstall BrowserPick…** restores your previous default browser, removes the
login item, deletes rules, history and preferences, then reveals the app in Finder so you can move
it to the Trash.
