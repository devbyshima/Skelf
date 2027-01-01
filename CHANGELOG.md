# Changelog

All notable changes to Skelf are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project follows
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Each version's section is published verbatim as its GitHub Release notes, so it's written for
users. Entries go under **Added**, **Changed**, **Deprecated**, **Removed**, **Fixed**, or
**Security**, newest version first.

Releases come off `release/X.Y` branches: `vX.Y.Z-beta.N` on the beta channel, `vX.Y.Z` on
production. `## [Unreleased]` is what's on the branch but not yet tagged. See
[RELEASING.md](RELEASING.md).

## [Unreleased]

## [2.0.1] - 2027-01-01

### Fixed

- **Launch at Login** refused to turn on when another copy of Skelf, in another folder, was the one
  macOS opened at login. Skelf now takes that copy off the list first. When you turned Skelf off in
  System Settings, the switch takes you there, since only you can allow it again. When you come back the
  switch shows what you chose.
- Opening a skill or a folder from the menu bar leaves the welcome, which used to stay in front of it.
- Turning **Apple Intelligence** off also takes its card off skills it had described before, and its
  switch in the welcome stays where it is.
- **Reduce Motion** in System Settings now keeps the cards, the banner and the welcome still, too.
- The card of a skill that is off no longer flashes bright while cards move.
- **Download Pictures Again** brings back every picture, and a damaged one is downloaded anew.
- The Terminal command shown when a plugin can't be uninstalled works when it's copied.

## [2.0.0] - 2027-01-01

### Added

- **Beta release channel.** Settings ▸ Updates has an **Include Beta Releases** switch: with it on,
  the updater also offers pre-release builds (`X.Y.Z-beta.N`) that are stabilizing toward the next
  version, and moves you onto the final build once it ships. Off by default, and the Updates pane
  now names the channel the running build came from.

- Comprehensive skill detection. Skelf now finds skills wherever Claude Code keeps them, instead
  of reading a single `~/Dev` base: it honors `CLAUDE_CONFIG_DIR` / `XDG_CONFIG_HOME`, scans every
  Claude config base (`~/.claude`, `~/.config/claude`), keeps the `npx skills` installer layout, and
  does a bounded scan of common code folders (`~/Dev`, `~/Developer`, `~/Projects`, …) for
  project-level `.claude/skills`.

- **Plugin skills, grouped by creator.** Skelf shows the skills of every Claude Code plugin you have
  installed, copies their full command (`/<plugin>:<skill>`), and works out who made each plugin.
  They share one folder with anything else you have from the same creator. Plugins you turned off
  show as off, and plugins a marketplace only offers are left out.

- **A folder for what comes with Claude.** The skills built into Claude Code, and the ones Anthropic
  adds to the Claude app and to claude.ai accounts, now appear in a folder named Claude.

- **Delete a skill** from its page or its card's ⋯ menu. The skill, its copies and the links to it go
  to the Trash, and its entries leave the installer's records and Claude Code's settings. For a
  plugin's skill, Skelf offers to uninstall the plugin; one that's also installed elsewhere, for
  another project say, stays there, and the question says so. What comes with Claude can't be deleted.

- **A first look around.** New users get five short steps: what Skelf is, the skills it found, how to
  copy one, the menu bar, and a few settings. Help ▸ Welcome to Skelf shows it to everyone else.

- **Find a missing skill.** Settings ▸ Skills counts the skills by where they were found, searches
  your home folder for more, and takes folders of your own to look in.

### Changed

- **Black and white.** Skelf is now drawn in black, white and the greys between them, in light and dark,
  with new two-tone icons, its own typeface and a new app icon. The pictures keep their colors.

- **The home page** has Skelf's mark and name on top and search as an icon that opens into a field.
  The bar goes away while you scroll down. Settings and New Folder are in the menus (⌘, and ⌘N).

- **Cards** are glass over their picture. Favorites is a star cut out of one of them, and a creator's
  photo fills their card. The cards move with the window while you resize it, without stutter.

- **Sharper pictures.** Every picture is large enough for its place, and the framed, blurry and labelled
  ones are gone. Some skills get another picture. They download again once.

- **A skill's page** is its `SKILL.md`, with its name on clear glass over the picture and Apple
  Intelligence's explanation first beside it. Code is set in panes and lists line up.

- **The menu** opens straight under the menu bar, without an arrow. Search is an icon that opens into a
  field, by a click, ⌘F or just typing.

- **Empty pages** show a small moving picture of Skelf itself, with one line of text.

- **Settings** are laid out in a sidebar: General, Skills, Appearance and Updates. Intelligence moved into
  General.

- **The update window** is smaller and shows one thing at a time.

- **The disk image** has a new look.

- The **Favorites** folder appears once you favorite a skill, instead of sitting there empty.

- Skills you turned off in Claude Code's settings (`skillOverrides`) now show as off.

- Far fewer skills are left without a creator. Skelf now reads the `npx skills` global record, and
  recognizes skills installed from a website, exported by Xcode, copied from a repo you have cloned,
  or kept in a project, which go under the project's GitHub owner or the name in the skill's licence.

- **Skelf is open source** under the **GNU General Public License v3.0**: use, study, change and share it,
  and publish the source of any version you pass on. The Skelf name and icon are not covered. Versions up
  to 1.5.3 remain under MIT, and the 1.6.0 betas under AGPL-3.0.

### Fixed

- Skills that sit straight in a folder's `.claude/skills` were missed when that folder also used the
  `npx skills` installer (`.agents/skills`). Both are read now.

- Quotes in a skill's text were all closing ones, and links to code showed their backticks.

- A picture stayed too small for its card when the window was resized with the pointer over it.

- The same skill no longer shows twice when you have it both in a plugin and as a copy in a project.

### Removed

- The tip that followed the pointer over a card, with the skill's name, command and creator.

## [1.5.3] - 2026-06-24

### Changed

- The "update available" prompt is now a designed window — the app icon, the new version, the
  release's rendered notes, and an in-window **download → verify → install** progress (with a live
  download percentage) — replacing the plain alert and the separate floating progress HUD.

## [1.5.2] - 2026-06-24

### Added

- Empty states in the main window — a search with no matches, an empty Favorites or folder, and a
  fresh install with no skills yet now show a clear message and guidance instead of a blank grid.

### Fixed

- The window's **New Folder** and **Settings** toolbar buttons no longer occasionally render on
  the wrong side (by the traffic lights) with a flicker — they're pinned to the trailing edge.

## [1.5.1] - 2026-06-24

### Fixed

- The **menu-bar icon** is now visible in release builds. It ships as a vector PDF template loaded
  through AppKit's standard template path, replacing a runtime-rasterized bitmap that rendered
  blank in the live status bar when the app was built against the macOS 26 SDK.

## [1.5.0] - 2026-06-21

### Changed

- In **Menu Bar Only** mode, **⌘Q** (and closing the window) tucks Skelf back into the menu bar
  instead of quitting, so the icon keeps running; in the regular windowed mode ⌘Q quits as usual.
  **Quit Completely** — in the menu-bar ⋯ menu and the app menu (⌥⌘Q) — always fully exits and
  removes the icon.
- With **Menu Bar Only** on, launching at login now opens just the menu-bar icon — the main
  window no longer pops up. Opening Skelf yourself still shows the window.
- The **Settings** window is rebuilt as classic macOS preferences — native toolbar tabs
  (General, Appearance, Intelligence, Updates) with native checkbox controls — instead of one
  long scrolling list.

## [1.4.0] - 2026-06-21

### Added

- One-click releasing: a **Cut Release** workflow (Actions → Run workflow) bumps the version,
  promotes the changelog, and pushes the tag — which `release.yml` then builds and publishes.

### Changed

- Skill detail page redesign: **Back, Copy and Favorite** moved into a transparent window
  toolbar, leveled with the traffic lights, over a taller full-bleed artwork banner.
- The banner now **ripples** (Metal shader) when a skill opens and when it's clicked; a click
  ripples, then the artwork popup **bounces in at the window centre**.
- Buttons animate only on click — a spring-pop that always returns to full size (no hover
  movement, and they can no longer get stuck shrunk).
- The on-device **EXPLANATION** (formerly "In Plain English") prewarms and prefetches its
  Foundation Models summary on card hover so it appears faster, and reads as one flowing
  sentence ("… — best for …").

### Fixed

- Detail cards now follow light/dark appearance changes instead of keeping their build-time
  colors.
- The window background no longer leaks as a strip above the banner.

## [1.3.0] - 2026-06-20

### Changed

- A look-and-feel revamp with Metal-shader and motion polish (all honoring Reduce Motion):
  - The artwork popup is rebuilt in SwiftUI — a fixed-size, ratio-preserving card in a thin
    Liquid-Glass frame with a Metal **ripple** shader that radiates on open and on click.
  - Skill cards gain a parallax artwork **zoom on hover** and a crossfade + **shimmer** sweep
    as each NASA image loads in.
  - Folders, skills, and the detail view **cascade in** with a staggered ease-out entrance.
  - Tactile **press feedback** on every button (card controls, Copy, detail sidebar), a green
    copy-confirmation wash, and an expanding ring when a skill is favorited.
  - A subtle legibility shadow on card and banner text over the space art.

## [1.2.0] - 2026-06-20

### Added

- On-device natural-language skill search. Type a task in plain words ("my emails keep
  landing in spam", "review my Swift for data races") and Skelf ranks the skills that fit,
  powered by Apple's Foundation Models — fully on-device, offline, and private. It augments
  the search box in both the main window and the menu-bar popover, and falls back to the
  existing substring search when Apple Intelligence is unavailable.
- Plain-English skill summaries. The detail view shows an on-device, jargon-light "in plain
  English" take on each skill beneath its raw description.
- An "On-Device AI Search" toggle in **Settings ▸ Intelligence** (default on).

### Changed

- Skill-card art is now public-domain space imagery from NASA, drawn from a hand-curated
  pool and assigned a distinct image per skill — replacing the Art Institute paintings.
  Clicking a card's banner now opens the full image edge-to-edge. Generated offline art
  remains the fallback when covers are off or a download fails.

## [1.1.0] - 2026-06-19

### Added

- Built-in auto-update. Skelf checks GitHub for a newer release on launch and once a day,
  verifies the download against the published `SHA256SUMS`, then swaps itself in place and
  relaunches. A "Check for Updates…" item (app menu and the popover's ⋯ menu) runs it on
  demand, and **Settings ▸ Updates** has an "Automatically Check for Updates" toggle.

## [1.0.1] - 2026-06-19

### Fixed

- Menu-bar icon never appeared in release builds. The Skelf mark was loaded straight from
  `skelf.svg` into a vector-only `NSImage`, which the live menu bar composites as blank; it's
  now rasterized to a bitmap template image (with an SF-symbol fallback) so the icon always shows.

## [1.0.0] - 2026-06-19

### Added

- Browse installed Claude Code skills as a grid of cards, each backed by a unique
  public-domain painting (Art Institute of Chicago) with a generated offline fallback.
- Per-creator auto-folders, a Favorites folder, and display-only folders you make yourself.
- Two-column skill detail with rendered SKILL.md and a centered painting panel.
- Global search across every folder and skill, identical in the window and the menu-bar popover.
- Menu-bar popover with a global ⌥⌘S toggle hot-key.
- Settings window (Launch at Login, Menu Bar Only, Global Shortcut, Appearance, painting
  covers, Refresh Painting Art, Reduce Motion, Play Sounds) and a full macOS menu bar.
- Live updates via an FSEvents watcher on the skill directories.
- A minimal Liquid Glass hover tip on cards (name, slash command, creator).
- CLI modes: `--version`, `--list`, `--copy`, `--open`, `--enter`, `--popover`.

### Changed

- Restructured from a single source file into focused files under `Sources/Skelf/`, added a
  SwiftPM `Package.swift` (opens in Xcode / `swift build`), CI, SwiftLint, and contributor docs.

[Unreleased]: https://github.com/devbyshima/skelf/compare/v2.0.1...HEAD
[2.0.1]: https://github.com/devbyshima/skelf/releases/tag/v2.0.1
[2.0.0]: https://github.com/devbyshima/skelf/releases/tag/v2.0.0
[1.5.3]: https://github.com/devbyshima/skelf/releases/tag/v1.5.3
[1.5.2]: https://github.com/devbyshima/skelf/releases/tag/v1.5.2
[1.5.1]: https://github.com/devbyshima/skelf/releases/tag/v1.5.1
[1.5.0]: https://github.com/devbyshima/skelf/releases/tag/v1.5.0
[1.4.0]: https://github.com/devbyshima/skelf/releases/tag/v1.4.0
[1.3.0]: https://github.com/devbyshima/skelf/releases/tag/v1.3.0
[1.2.0]: https://github.com/devbyshima/skelf/releases/tag/v1.2.0
[1.1.0]: https://github.com/devbyshima/skelf/releases/tag/v1.1.0
[1.0.1]: https://github.com/devbyshima/skelf/releases/tag/v1.0.1
[1.0.0]: https://github.com/devbyshima/skelf/releases/tag/v1.0.0
