# BrowserPick design system

BrowserPick follows the macOS 26 Human Interface Guidelines for Liquid Glass: glass is used for the
floating/control layer (the chooser, its options card, glass buttons, onboarding cards), while
content (lists, forms) stays on opaque system backgrounds.

![Chooser with the Remember section open](images/chooser-remember.png)

## Tokens (`BrowserPick/DesignSystem/Tokens.swift`)

| Token | Value | Use |
|---|---|---|
| `ChooserPanel.cornerRadius` | 26 | Chooser surface (one `NSGlassEffectView`, window shadow follows it) |
| `Radius.tile` / `Radius.card` | 16 | Browser tiles, cards |
| `Radius.button` | 10 | Buttons |
| Spacing | 4 · 8 · 12 · 16 · 24 · 32 | 8-pt grid; padding uses 12 / 16 / 24 |
| `Size.browserIcon` | 64 pt | Chooser icons (rasterised once at @2x) |
| `Size.tileWidth` | 96 pt | Tile column |
| `Motion.appear` | spring 0.24 s | Panel appear (scale 0.96 → 1 + opacity) |
| `Motion.hover` | spring 0.18 s | Tile lift |
| `Motion.morph` | spring 0.24 s | Options card, Remember section, shortcuts legend |
| `brandGradient` | #295CFA → #7D4AF2 | The only custom colour: fallback ring, countdown ring, icon, illustrations |

Colours are otherwise system semantic colours and `Color.accentColor`; all views work in light,
dark and Increase Contrast, with any accent colour.

## Components

| Component | File | Notes |
|---|---|---|
| `glassSurface(in:)` | `DesignSystem/Glass.swift` | `.glassEffect(.regular, in:)`; under **Reduce Transparency** falls back to an opaque window-background fill with a hairline (stronger under Increase Contrast). |
| `.adaptiveGlass` / `.adaptiveGlassProminent` | `Glass.swift` | `.glass` / `.glassProminent` button styles, falling back to bordered styles under Reduce Transparency. |
| `motionAware(_:value:)` | `Glass.swift` | Animation that is removed entirely under **Reduce Motion**. |
| `DefaultStatusBadge` | `Components.swift` | ✓ Default / ✗ Not default pill — onboarding, Settings › General, menu bar. |
| `Keycap` | `Components.swift` | Keyboard hints on tiles and in the footer. |
| `EmptyStateView` | `Components.swift` | SF Symbol illustration + title + message; used by every list. |
| `PermissionRow` | `Components.swift` | Green check (uses), shield (never), dashed circle (optional). |
| `BrowserTile` | `Chooser/BrowserTile.swift` | 52 pt icon, number keycap, hover fill, selection fill + ring (accent), brand dot on the fallback browser. |
| `BrowserOptionsSection` | `Chooser/BrowserTile.swift` | Inline section under the grid with capsule `ChipButtonStyle` actions (no glass on glass). |
| `MenuBarIcon` | `MenuBar/MenuBarIcon.swift` | 18 pt vector template glyph: normal, paused (dimmed + pause bars), attention (dot). |

## Patterns

* **Chooser**: one glass panel sized exactly to the window, so the system shadow follows its rounded
  shape. Header (source app icon, host, middle-truncated URL, countdown, shortcuts and close buttons,
  cleaning summary with Undo), tile row (grid above six), inline options and Remember sections
  separated by hairlines, footer with the remember menu and key hints. `scripts/snap-chooser.sh`
  renders every state of a Debug build without showing it on screen. Every control has `.help` and VoiceOver labels/hints.
* **Settings**: `NavigationSplitView`, sidebar icons in system palette colours, grouped `Form`s,
  confirmation dialogs for every destructive action, empty states everywhere.
* **Onboarding**: 720 × 560, gradient backdrop, glass cards, page dots, Back/Continue glass buttons
  morphing via `glassEffectID`, pages slide/fade (fade only under Reduce Motion).

![Onboarding welcome](images/onboarding-welcome.png)
![Onboarding — what BrowserPick can and cannot access](images/onboarding-permissions.png)
![Settings › Rules with the live "Test a link" field](images/settings-rules.png)

## App icon

`BrowserPick/Resources/AppIcon.icon` (Icon Composer format): a plug above three sockets on deep indigo
(`art.png`, flat artwork), with only the system's own edge highlight around the rounded square.
`docs/images/icon.png` is the flattened export. The menu bar icon (`MenuBarIcon`) is the same
plug and sockets as a vector template image.

## Accessibility

Full keyboard control of the chooser (1–9, arrows, Return, R to remember, Esc, ⌘C, ⌘⇧C, ⌘Z, ?; Tab and Space keep their standard Full Keyboard Access roles);
VoiceOver labels, hints, values and selection traits on tiles; the countdown ring exposes its state;
Reduce Motion and Reduce Transparency respected everywhere; strings live in `Localizable.xcstrings`
(English).
