<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/icon-light.png" />
    <img src="docs/images/icon-dark.png" width="96" alt="Skelf" />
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

  <img src="https://img.shields.io/badge/Status-Open%20Source-707070?style=for-the-badge&labelColor=171717" alt="Status" />
  <img src="https://img.shields.io/badge/Stack-Swift%20%7C%20SwiftUI-707070?style=for-the-badge&labelColor=171717" alt="Stack" />
  <img src="https://img.shields.io/badge/Platform-macOS%2026%2B-707070?style=for-the-badge&labelColor=171717" alt="Platform" />

</div>

<br>

## <img src="https://api.iconify.design/lucide/telescope.svg?color=%23707070" width="20" height="20">&nbsp; The Problem
Claude skills pile up in folders you never open, and you end up using the few you remember.

<table width="100%">
  <tr>
    <td width="33%" valign="top" align="center">
      <h3 align="center">Hidden in folders</h3>
      <p align="center">They sit in <code>~/.claude</code>, in plugins and in every project, each one a file you'd have to open to read.</p>
    </td>
    <td width="33%" valign="top" align="center">
      <h3 align="center">Easy to forget</h3>
      <p align="center">A skill only helps if you know it's there and can type its name.</p>
    </td>
    <td width="33%" valign="top" align="center">
      <h3 align="center">No overview</h3>
      <p align="center">Nothing shows you what each one does, who made it, or whether it's on.</p>
    </td>
  </tr>
</table>

<br>

## <img src="https://api.iconify.design/lucide/cpu.svg?color=%23707070" width="20" height="20">&nbsp; The Solution
Skelf reads the skills already on your Mac and keeps them one click away. It never edits a skill or Claude's settings, and deletes a skill only when you ask.

1. **Find:** Skelf looks in Claude's own folders, installed plugins, the skills that come with Claude and the projects in your code folders, and notices when one is added, changed or removed.
2. **Browse:** every skill is a card, grouped by who made it. Open one to read its `SKILL.md`, with what it does in plain words beside it.
3. **Search:** write what you need, like "plan a feature", and Apple Intelligence picks the skills that fit. Without it, search matches words.
4. **Copy:** take a skill's command from its card, its page or the menu bar, which <kbd>⌥</kbd><kbd>⌘</kbd><kbd>S</kbd> opens from any app, and paste it into Claude.
5. **Tidy up:** star your favorites, make folders of your own, and delete what you no longer use. It goes to the Trash.

The places it looks are in [Finding skills](docs/finding-skills.md), every setting in [Settings](docs/settings.md), and how the code fits together in [ARCHITECTURE.md](ARCHITECTURE.md).

<br>

## <img src="https://api.iconify.design/lucide/shield-check.svg?color=%23707070" width="20" height="20">&nbsp; Privacy

| **What** | **Where it goes** |
| :-- | :-- |
| **Your skills** | Read from your disk. Their text is never sent anywhere. |
| **Search and explanations** | Apple Intelligence, on your Mac. |
| **Folders and favorites** | Skelf's own settings on your Mac. Claude's files are left alone. |
| **Pictures of space** | Downloaded from NASA. Turn them off in Settings. |
| **Creators** | Their picture, and a check that a skill's page exists, come from GitHub. |
| **Updates** | Downloaded from GitHub and checked before they're installed. |
| **Usage** | Nothing is counted. No account, no analytics, no third-party packages. |

More in [Privacy](docs/privacy.md).

<br>

## <img src="https://api.iconify.design/lucide/images.svg?color=%23707070" width="20" height="20">&nbsp; Visuals

| Skills | A skill |
| :---: | :---: |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/skills-light.webp" /><img src="docs/images/skills-dark.webp" width="384" alt="Skills: a grid of cards, each with a picture of space, its name and a Copy button" /></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/skill-light.webp" /><img src="docs/images/skill-dark.webp" width="384" alt="A skill's page: its picture, its SKILL.md, what it does, who made it and a Copy button" /></picture> |
| **Search** | **Menu bar** |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/search-light.webp" /><img src="docs/images/search-dark.webp" width="384" alt="Search: three skills found for plan a feature" /></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-light.webp" /><img src="docs/images/menu-dark.webp" width="384" alt="The menu: four favorite skills with copy buttons, and a creator's folder" /></picture> |
| **Settings** | **Welcome** |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-light.webp" /><img src="docs/images/settings-dark.webp" width="384" alt="Settings: how many skills were found, and where" /></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/welcome-light.webp" /><img src="docs/images/welcome-dark.webp" width="384" alt="The first step for a new user: skills flying out of a Mac's screen" /></picture> |

The skills in the pictures are [Matt Pocock's](https://github.com/mattpocock/skills).

<br>

## <img src="https://api.iconify.design/lucide/layers.svg?color=%23707070" width="20" height="20">&nbsp; Tech Stack

| **Part** | **Technology** |
| :-- | :-- |
| **App** | Swift, SwiftUI and AppKit, Liquid Glass |
| **Search and explanations** | Apple Intelligence through Foundation Models |
| **Motion** | Core Animation, a Metal shader, SceneKit for the welcome |
| **Skills** | Read straight from disk, watched with FSEvents |
| **Updates** | GitHub Releases, with a SHA-256 check |
| **Build** | A Swift package, and `build.sh` for the app |

<br>

## <img src="https://api.iconify.design/lucide/rocket.svg?color=%23707070" width="20" height="20">&nbsp; Getting Started
You need a Mac on macOS 26 or later. Download `Skelf.dmg` from the [latest release](https://github.com/devbyshima/Skelf/releases/latest), open it and drag Skelf into Applications.

macOS stops Skelf the first time, as it isn't signed with an Apple Developer ID. Go to **System Settings ▸ Privacy & Security**, click **Open Anyway**, then **Open**. You do this once, and Skelf keeps itself up to date from there.

To build it from source instead, you need Xcode 26 or later:

```bash
git clone https://github.com/devbyshima/Skelf.git
cd Skelf
./build.sh
open Skelf.app
```

Scripts, the command line and how to send a change are in [Development](docs/development.md).

<br>

## <img src="https://api.iconify.design/lucide/map.svg?color=%23707070" width="20" height="20">&nbsp; Roadmap
- [x] **Every skill** on the Mac, from plugins, projects and Claude itself, grouped by creator
- [x] **Menu bar** with favorites, folders and search, one shortcut away
- [x] **Apple Intelligence** to search by need and explain each skill
- [x] **Updates** from inside the app, with a beta channel
- [x] **A welcome** that checks every skill was found
- [ ] **A signed download**, so macOS opens Skelf without asking (needs a paid developer team)

<br>

## <img src="https://api.iconify.design/lucide/heart-handshake.svg?color=%23707070" width="20" height="20">&nbsp; Acknowledgements
- Pictures of space courtesy of [NASA](https://images.nasa.gov) and its partners; the ones that come with Skelf are credited in [Pictures](docs/pictures.md)
- [Space Grotesk](https://github.com/floriankarsten/space-grotesk) by Florian Karsten, under the SIL Open Font License 1.1
- [Keyline Icons](https://github.com/keyline-icons/keyline-icons), under the MIT License

Claude is a trademark of Anthropic, and macOS of Apple Inc.; Skelf is not affiliated with or endorsed by Anthropic, Apple or NASA.

Skelf is open source under the [GNU General Public License v3.0](LICENSE): use, study, change and share it, and publish the source of any version you pass on under the same license. The Skelf name and icon are not covered; a modified version needs its own. Versions up to 1.5.3 remain under MIT, and the 1.6.0 betas under AGPL-3.0.

<br>

<div align="center">

[![GitHub](https://img.shields.io/badge/GitHub-171717?style=flat&logo=github&logoColor=white)](https://github.com/devbyshima)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-171717?style=flat&logo=ko-fi&logoColor=white)](https://ko-fi.com/devbyshima)

</div>

<p align="center">
  <sub>Made by Shima</sub>
</p>
