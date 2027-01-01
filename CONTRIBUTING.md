# Contributing to Skelf

Thanks for your interest in Skelf! It's a small, single-target native macOS app, so
contributing is straightforward.

## Requirements

- **macOS 26+** (Skelf adopts Liquid Glass and targets the macOS 26 SDK).
- **Xcode 26+** — needed for the macOS 26 SDK and SwiftUI's macro plugin.

## Build & run

Two ways, both from the repo root:

```bash
# 1. Open the package in Xcode and hit Run
open Package.swift

# 2. Or build the fully bundled, ad-hoc-signed Skelf.app from the command line
./build.sh && open Skelf.app
```

`swift build` also works. `build.sh` is the one that produces a real `.app` (icon,
`Info.plist`, menu-bar resources) and locates Xcode's SwiftUI macro plugin for plain
`swiftc`.

## Project layout

The app is one SwiftPM target split into focused files under `Sources/Skelf/`:

| File | Contents |
|------|----------|
| `App.swift` | `@main` entry, AppDelegate, status item, menus, command-line modes |
| `Navigation.swift` | SwiftUI shell, observable model, top bar and search, representables |
| `Theme.swift`, `Icon.swift`, `Rag.swift` | colors and typeface, icons, how text is broken into lines |
| `Skills.swift`, `Plugins.swift`, `ClaudeSkills.swift`, `Origins.swift` | where skills are found and who made them, FSEvents watcher, favorites, folder tree |
| `SkillPlaces.swift` | counts by place, the search of the home folder, added folders |
| `Grid.swift`, `Cards.swift` | collection view, flow layout, the cards |
| `Arrival.swift`, `Reflow.swift` | how the cards come in after the onboarding, and how they move while the window is resized |
| `Detail.swift`, `Insight.swift`, `Markdown.swift` | a skill's page, Apple Intelligence's card on it, GitHub-style Markdown |
| `RippleBanner.swift`, `ArtworkPopup.swift`, `Shaders.metal` | the picture on a skill's page and its ripple |
| `MenuBar.swift` | the menu, toast, painting panel |
| `EmptyState.swift`, `Isometric.swift` | empty pages and their moving pictures |
| `Onboarding.swift`, `OnboardingScene.swift` | the five steps for new users, and the SceneKit world behind them |
| `SettingsView.swift`, `AppSupport.swift`, `LoginItem.swift` | the Settings window; settings, sounds, appearance, global hot key, opening at login |
| `SkillFinder.swift`, `Removal.swift` | on-device AI search and explanations; deleting a skill |
| `Art.swift` | NASA pictures and avatars: download, sizes, cache |
| `Updater.swift`, `UpdateWindow.swift` | update check, SHA-256 verify, install in place; its window |
| `Bundle+Skelf.swift`, `FeatureFlags.swift` | resource bundle and version; unfinished features |

Runtime resources live in `Sources/Skelf/Resources/`: `art-map.json` (the NASA pictures), `iso.js` (how the
empty pages' pictures move), `Empty/`, `Icons/`, `Fonts/`, and the menu-bar icon. They load through
`skelfResourceBundle`, so both SwiftPM (`Bundle.module`) and `build.sh` (`Bundle.main`) find them. App-packaging
assets (`Skelf.icon`, `Skelf.icns`, `AppIcon/`) stay in `Resources/`.

## Branches

`main` is the trunk — **every new feature starts here**, on a short-lived branch PR'd into main.

When a version is feature-complete it gets a `release/X.Y` branch, which stabilizes into a beta
and then a production release. Those branches take **bug fixes only, never new features**.

| Your change | Base your branch on | Merge into |
|---|---|---|
| A new feature or improvement | `main` | `main` |
| A bug that only exists on main | `main` | `main` |
| A bug that shipped in a release | the **oldest** `release/X.Y` that has it | that release branch |

If your fix goes to a release branch, it also has to reach every newer release branch and `main`,
or it comes back as a regression when people upgrade. A maintainer handles that propagation — but
say so in the PR, so it doesn't get missed.

Two rules that keep this working:

- **Never merge `main` into a release branch.** That drags features into a stabilizing version.
  Traffic only ever flows release branch → newer release branch → main.
- **Don't edit `SKELF_VERSION` in `build.sh`.** It's the single source of truth for the version and
  the release workflows own it.

If a feature isn't finished but you'd like it on main anyway, put it behind a feature flag
(`Sources/Skelf/FeatureFlags.swift`) so it ships dark. Flags are temporary: delete the flag and
its branches when the feature goes out.

The whole flow (cutting a release, running a beta, promoting, hotfixes) is written out with
commands in [RELEASING.md](RELEASING.md).

## Before you open a PR

- Keep the diff focused; match the surrounding style.
- Run **SwiftLint** if you have it (`brew install swiftlint && swiftlint`). The config is
  intentionally lenient.
- Make sure it builds: `swift build` **and** `./build.sh`.
- Update `CHANGELOG.md` under "Unreleased" for anything user-facing — that section becomes the
  release notes verbatim, so write it for a user, not for a reviewer.

## Reporting bugs / requesting features

Open an issue using the templates. Include your macOS version and steps to reproduce.

## License

By contributing, you agree that your work is licensed under the [GNU General Public License v3.0](LICENSE),
like the rest of Skelf.
