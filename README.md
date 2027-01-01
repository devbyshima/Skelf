<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/AppIcon/Skelf-iOS-Default-128@2x.png" />
    <img src="Resources/AppIcon/Skelf-iOS-Dark-128@2x.png" width="96" alt="Skelf" />
  </picture>
</p>

<h1 align="center">Skelf</h1>

<p align="center">
  <b>All your Claude skills in one place, in the Mac menu bar</b>
</p>
<p align="center">
  Skelf finds the skills installed on your Mac, shows each one as a card, and copies its command to paste into Claude.
</p>

<div align="center">

  <img src="https://img.shields.io/badge/Status-Open%20Source-707070?style=for-the-badge&labelColor=171717" alt="Status: open source" />
  <img src="https://img.shields.io/badge/Stack-Swift%20%7C%20SwiftUI%20%2B%20AppKit-707070?style=for-the-badge&labelColor=171717" alt="Stack: Swift, SwiftUI and AppKit" />
  <img src="https://img.shields.io/badge/Platform-macOS%2026%2B-707070?style=for-the-badge&labelColor=171717" alt="Platform: macOS 26 or later" />

</div>

<br>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/home-light.webp" />
    <img src="docs/images/home-dark.webp" width="840" alt="Skelf's window: a grid of skills, each a card with a picture of space, its name and a Copy button" />
  </picture>
</p>

## Features

- **Every skill, found for you.** Skelf reads Claude's own folders, installed plugins, the skills that come with Claude, and the projects in your code folders. It notices when a skill is added, changed or removed.
- **Grouped by who made them.** A creator with two or more skills gets a folder. Make your own folders too; they never touch Claude's files.
- **Copy a command** from a card, a skill's page or the menu bar, and paste it into Claude.
- **The menu bar.** Favorites and the folders you choose, one click away. <kbd>⌥</kbd><kbd>⌘</kbd><kbd>S</kbd> opens it from any app, and you can start typing to search.
- **Search by what you need.** Write a task in plain words and Apple Intelligence picks the skills that fit, on your Mac. Without it, search matches words.
- **A page for every skill**, with its `SKILL.md`, who made it, and what it does in plain words.
- **Delete a skill** you no longer use. Its files go to the Trash, and a plugin's skill takes its plugin with it, after asking.
- **Updates itself** from GitHub Releases, after checking the download.

## Screenshots

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/skill-light.webp" />
    <img src="docs/images/skill-dark.webp" width="840" alt="A skill's page: its picture across the top, its SKILL.md, and beside them a plain explanation, its creator and a Copy button" />
  </picture>
</p>

| Menu bar | Settings |
| :---: | :---: |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-light.webp" /><img src="docs/images/menu-dark.webp" width="346" alt="The menu: four favorite skills, each with a copy button, and a creator's folder" /></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-light.webp" /><img src="docs/images/settings-dark.webp" width="440" alt="Settings, showing how many skills were found and where" /></picture> |

## Install

Skelf needs **macOS 26 (Tahoe) or later**.

1. Download `Skelf.dmg` from the [latest release](https://github.com/devbyshima/Skelf/releases/latest).
2. Open it and drag Skelf into Applications.
3. Open Skelf. macOS stops it the first time, as it isn't signed with an Apple Developer ID. Go to **System Settings ▸ Privacy & Security**, scroll down, click **Open Anyway**, then **Open**. You do this once.

Skelf then keeps itself up to date. You can turn that off in **Settings ▸ Updates**.

## Build

You need Xcode 26 or later.

```bash
git clone https://github.com/devbyshima/Skelf.git
cd Skelf
./build.sh && open Skelf.app
```

`open Package.swift` opens it in Xcode, `swift build` checks that it compiles, and `./scripts/make-dmg.sh` makes the disk image. How the code fits together is in [ARCHITECTURE.md](ARCHITECTURE.md).

## Settings

Open them with <kbd>⌘</kbd><kbd>,</kbd> or from the menu's ⋯ button.

| Pane | What's in it |
| :-- | :-- |
| **General** | Launch at Login, Menu Bar Only, Open with ⌥⌘S, Play Sounds, Apple Intelligence |
| **Skills** | How many skills were found and where, a search of your home folder, and folders of your own to look in |
| **Appearance** | System, Light or Dark, Space Pictures, Download Pictures Again, Reduce Motion |
| **Updates** | Check Now, Check Automatically, Include Beta Releases |

With Menu Bar Only on, <kbd>⌘</kbd><kbd>Q</kbd> closes the window and leaves Skelf in the menu bar. **Quit Completely** (<kbd>⌥</kbd><kbd>⌘</kbd><kbd>Q</kbd>) always quits it.

## Where It Looks

| Place | What it finds |
| :-- | :-- |
| `~/.claude/skills`, `~/.config/claude/skills`, `$CLAUDE_CONFIG_DIR`, `$XDG_CONFIG_HOME/claude` | Your own skills |
| `.agents/skills` in your home folder, `~/Dev` and projects | Skills installed with `npx skills`, with their source from its lock file |
| `plugins/` in Claude's config folder | The skills of installed plugins, and whether each plugin is on |
| `~/Library/Application Support/Claude` | The skills that come with the Claude app. Those built into Claude Code have no files, so Skelf keeps a list of them. |
| `~/Dev`, `~/Developer`, `~/Projects`, `~/code` and similar | Projects with a `.claude/skills` or `.agents/skills` folder |

If one is missing, search the home folder or add a folder in **Settings ▸ Skills**. `SKILLS_DEV_DIR=…` changes the base folder of the installer.

A skill shows as off when Claude Code's settings turn it or its plugin off, or when the installer has no link for it in `.claude/skills`. The same skill in two places shows once.

## Command Line

```bash
Skelf.app/Contents/MacOS/Skelf --version          # the version
Skelf.app/Contents/MacOS/Skelf --list             # every skill, and whether it's on
Skelf.app/Contents/MacOS/Skelf --copy <skill>     # copies its command
open Skelf.app --args --open <skill>              # opens its page
open Skelf.app --args --enter <folder>            # opens a folder
open Skelf.app --args --popover                   # opens the menu
```

## Privacy

Skelf has no account, no analytics and no telemetry. It reads skills from your disk, and uses the network for three things:

- **Pictures** from NASA (`images-assets.nasa.gov`). Turn them off with **Space Pictures** in Settings.
- **Creators' pictures, and a check that a skill's page exists**, from `github.com`.
- **Updates** from GitHub Releases, each checked against its published checksum before it's installed.

Apple Intelligence runs on your Mac. Pictures are kept in `~/Library/Caches/dev.fulltime.skelf`, and your folders, favorites and settings in `UserDefaults`.

## Contributing

Issues and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) says how to build, where things are and which branch to start from. Report security problems privately, as [SECURITY.md](SECURITY.md) explains.

## License

Skelf is open source under the [GNU General Public License v3.0](LICENSE): use, study, change and share it, and publish the source of any version you pass on under the same license. Versions up to 1.5.3 remain under MIT, and the 1.6.0 betas under AGPL-3.0. The Skelf name and icon are not covered; a modified version needs its own.

## Credits

- Pictures of space courtesy of [NASA](https://images.nasa.gov) and its partners. Skelf downloads them from NASA's library, and these come with it:
  - Cosmic Cliffs: NASA, ESA, CSA, STScI
  - Cat's Eye Nebula: NASA, ESA, Hubble
  - Andromeda: NASA/JPL-Caltech/UCLA, and NASA/JPL-Caltech (GALEX) on the disk image
  - Westerhout 5: NASA/JPL-Caltech/Harvard-Smithsonian CfA
  - Mimas: NASA/JPL/Space Science Institute
  - Jupiter: NASA/JPL-Caltech/SwRI/MSSS, processed by Thomas Thomopoulos, [CC BY](https://photojournal.jpl.nasa.gov/catalog/PIA25015)
- The screenshots show [Matt Pocock's skills](https://github.com/mattpocock/skills), under the MIT license
- [Keyline Icons](https://keylineicons.com), under the MIT license
- [Space Grotesk](https://github.com/floriankarsten/space-grotesk) by Florian Karsten, under the SIL Open Font License 1.1

Skelf is made by Shima. It isn't affiliated with or endorsed by NASA, Anthropic or Apple.
