<p align="center">
  <a href="https://macloving.app/apps/browserpick"><img src="docs/icon.png" width="128" height="128" alt="BrowserPick app icon"></a>
</p>

<h1 align="center">BrowserPick for Mac</h1>

<p align="center"><strong>The right browser for every link.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/browserpick"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/browserpick">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

Send every link to the right browser, profile or private window, by asking you or by following your rules.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

BrowserPick sits in your menu bar and stands in as your default browser. When any app opens a web link, it either shows a small chooser near your pointer or follows the rules you've set.

It's for people who keep more than one browser around: one for work, one for home, or a separate one for testing.

Use it to:

- Keep work links out of your personal browser
- Stop pasting links from one browser into another
- Click links in any app without wondering where they'll land

## Features

- **Chooser:** Pick a browser with a click or the keys 1 to 9, and press Space to remember the choice.
- **Rules:** Match by site, source app, URL pattern, path or time of day, and the first match wins.
- **Test a link:** Try any link against your rules and get a warning when one rule hides another.
- **Private windows:** Open links privately in Chrome, Firefox, Brave and other browsers that allow it.
- **Browser profiles:** Send links to a specific Chrome or Firefox profile after you choose that browser's settings folder.
- **Link cleaning:** Turn it on to strip tracking parameters and unwrap Google, Slack, Outlook and Facebook redirects.
- **Pause and override:** Pause routing for a while, or hold Option to bring the chooser back for one link.
- **Rule files:** Export your rules and add them on another Mac by double-clicking the file.

## Install

1. [Download BrowserPick](https://macloving.app/download/browserpick) from macloving.app.
2. Open the disk image and drag BrowserPick to Applications.
3. Open it. BrowserPick checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon

### Permissions

| Permission | Why |
| --- | --- |
| Default web browser | Links have to reach BrowserPick first, so macOS asks you to confirm it as your default browser. |
| Login Items | Starts BrowserPick quietly so the chooser is ready for your first link. The welcome guide turns this on, and you can switch it off there or in Settings. |

## Privacy

- **Network:** BrowserPick itself has no network access. The only traffic is the update check with macloving.app, which runs when you click Check for Updates or turn on automatic checks. Links are cleaned without fetching anything.
- **Your data:** Rules and settings stay on your Mac, with no analytics. BrowserPick never reads a browser's history, and from a browser's settings folder it reads only profile names and colours.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### Can it open links in a private Safari window?

No. Safari only allows that through Accessibility scripting, and BrowserPick doesn't ask for that access.

### Which browsers does it work with?

It finds the browsers on your Mac and knows Safari, Chrome, Arc, Dia, Edge, Vivaldi, Opera, Zen, Orion, LibreWolf, DuckDuckGo and Tor Browser, among others.

### How do I go back to my old default browser?

Click Restore Previous Default Browser in BrowserPick's settings, or change it in System Settings under Desktop & Dock.

### Does it keep a list of the links I open?

Only if you turn on history. It then keeps your last 200 links on this Mac and removes them after 24 hours, 7 days or 30 days.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/BrowserPick.git
cd BrowserPick
open BrowserPick.xcodeproj
```

Pick the **BrowserPick** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/BrowserPick/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [Clonewell](https://github.com/maclovingapp-org/Clonewell): Keeps a complete, verified copy of your Mac on another disk, up to date on a schedule and simple to restore.
- [Crossmount](https://github.com/maclovingapp-org/Crossmount): Read and write Windows and Linux disks on your Mac, right in Finder.
- [Edgehop](https://github.com/maclovingapp-org/Edgehop): Use one keyboard and mouse for your Mac and the PC beside it, moving the pointer across the shared screen edge.
- [Farscreen](https://github.com/maclovingapp-org/Farscreen): See and use your other Macs, Windows PCs and Linux computers from this Mac.

See [all apps](https://macloving.app/apps).

## License

BrowserPick is released under the [MIT license](LICENSE). Third-party parts keep their own licenses.

The Macloving and BrowserPick names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
