# The Skelf Architecture

<https://github.com/devbyshima/skelf>

## Introduction

Skelf is a native macOS menu-bar app for browsing the Claude Code skills installed on a Mac. It reads every `SKILL.md` it can find straight from disk, lays the skills out as a grid of image-backed cards grouped into a folder per creator, renders a skill's `SKILL.md` on its own page, and copies its slash command (`/<skill>`) to paste into a session. It lives in the menu bar (⌥⌘S from anywhere) or as a regular window, and updates itself from GitHub Releases.

It is one SwiftPM executable target, split into focused files under `Sources/Skelf/`. A SwiftUI `NavigationStack` shell with Liquid Glass toolbars hosts AppKit views for the grid and the detail page, and the menu-bar popover is AppKit. Everything is drawn in black, white and the greys between them (`Theme.swift`); only the pictures have colors. `SkillStore` is the one source of skills, reloaded by `SkillWatcher` as files change; `Favorites` and `FolderStore` keep the person's own organization in `UserDefaults`. The network is used only for NASA artwork, creators' GitHub avatars and update checks.

## What Skelf is NOT

- Skelf is not a skill manager. It reads skills from disk and never installs, enables, disables or edits them; the one thing it does is delete one, when asked. Its folders are display-only and never touch Claude's config.
- Skelf does not run skills. It copies `/<skill>` for the person to paste into a session.
- Skelf is not a cloud service: no account, no analytics, no telemetry.

## Major Components

### Skills [SWIFT]

#### [Sources/Skelf/Skills.swift](Sources/Skelf/Skills.swift)

`Skill` (its source, category, whether it is enabled, and `initiator`, the slash command), `SkillStore` (`discoverRoots()`: the installer layout, every Claude config base, and a bounded scan of code folders; `withoutDoubles`, which shows the same skill once; `parseFrontmatter`), `SkillWatcher` (FSEvents), `Favorites`, and `FolderStore` (the folder tree, a folder per creator through `autoCategorize`, and the folders shown in the menu bar).

#### [Sources/Skelf/SkillPlaces.swift](Sources/Skelf/SkillPlaces.swift)

`SkillPlaces`: how many skills were found and where (yours, projects, plugins, from Claude), the search of the home folder for projects kept elsewhere, and the folders a person added. `PlacesList` shows it in the onboarding and in Settings.

#### [Sources/Skelf/Plugins.swift](Sources/Skelf/Plugins.swift)

`PluginScanner` (the plugins Claude Code has installed, read from `installed_plugins.json` and the claude.ai `synced` manifests, never from a marketplace's own clone), `ClaudeSettings` (what Claude Code's settings files turn on and off, for plugins and for skills), `InstalledPlugin` (the skill directories it loads, whether it's on, and the repo and commit it came from) and `Creator` (who made a skill, and their GitHub account when it's known; its `key` matches an author's name to an account).

#### [Sources/Skelf/Origins.swift](Sources/Skelf/Origins.swift)

`Origin`: where a skill outside any plugin came from and who made it, from the installer's records (`records(in:)`) or, without one, from the files themselves (`unrecorded`: Xcode's exports, cloned repos, a licence, the project's git remote).

#### [Sources/Skelf/Removal.swift](Sources/Skelf/Removal.swift)

`SkillRemover`: asks, then moves a skill's copies and links to the Trash and takes its entries out of the JSON files that name it (`JSONText`, which leaves every other byte alone), or uninstalls its plugin with `claude plugin uninstall`. That takes away one install: a plugin can have one for the user and one per project, so the question names the ones that stay, and its skills are forgotten only when none do. `SkillRemoval` says which of the two a skill needs; nil means it can't be deleted.

#### [Sources/Skelf/ClaudeSkills.swift](Sources/Skelf/ClaudeSkills.swift)

`ClaudeSkillScanner`: the skills that come with Claude, from the Claude app's and claude.ai's manifests, plus the hand-kept list of the ones built into Claude Code, which has no files for them.

#### [Sources/Skelf/SkillFinder.swift](Sources/Skelf/SkillFinder.swift)

`SkillFinder`: on-device AI search (`rank(query:candidates:)`) and a plain-English summary of each skill through Apple Intelligence's Foundation Models, used only when `isAvailable`; search falls back to matching words.

#### [Sources/Skelf/Art.swift](Sources/Skelf/Art.swift)

`ArtStore` (each skill's NASA image, drawn from the bundled pool, kept on disk in the sizes it's shown in, with a generated fallback), `AvatarStore` (creators' GitHub avatars) and `GitHubVerifier` (checks that a skill's GitHub page exists).

### The Shell [SWIFTUI]

#### [Sources/Skelf/Navigation.swift](Sources/Skelf/Navigation.swift)

`SkelfModel` (the observable model: the navigation path of `Route`s and the clipboard for cut and paste), `SkelfRootView`, `FolderScreen` and `SkillDetailScreen`, the top bar and its search, and the representables that host the AppKit views (`GridRepresentable`, `DetailRepresentable`).

#### [Sources/Skelf/Theme.swift](Sources/Skelf/Theme.swift)

`Theme`: the colors, the typeface (Space Grotesk, `NSFont.skelf` and `Font.skelf`) and `Animation.flow`, which is nil with Reduce Motion. `Icon.swift` lists the icons, two-tone ones from Keyline; `Rag.swift` breaks texts into lines of about the same length and takes dashes out of them.

#### [Sources/Skelf/SettingsView.swift](Sources/Skelf/SettingsView.swift)

The Settings window: `SettingsPane` (General, Skills, Appearance, Updates) in a sidebar and rows of an icon, a name and a control.

#### [Sources/Skelf/Onboarding.swift](Sources/Skelf/Onboarding.swift)

The five steps a new user sees before the grid, over one isometric world built in SceneKit (`OnboardingScene.swift`), where things travel from step to step on springs. Help ▸ Welcome to Skelf shows it again.

#### [Sources/Skelf/EmptyState.swift](Sources/Skelf/EmptyState.swift)

`EmptyState`: a picture, a title and one line, wherever there is nothing to list. The pictures are in `Isometric.swift`, which paints what `Resources/iso.js` works out for each moment.

#### [Sources/Skelf/UpdateWindow.swift](Sources/Skelf/UpdateWindow.swift)

The update window: `UpdateModel`, `UpdateView` (with the release notes) and `UpdateWindowController`, which follows a download through verifying and installing.

### The Views [APPKIT]

#### [Sources/Skelf/App.swift](Sources/Skelf/App.swift)

`SkelfMain`, the `@main` entry, with the command-line modes (`--version`, `--list`, `--copy`), and `AppDelegate`: the status item and popover, the menus, the window, the watcher and the copy to the clipboard.

#### [Sources/Skelf/Grid.swift](Sources/Skelf/Grid.swift)

`GridViewController` over a `GridCollectionView` with `CardFlowLayout` and `SectionHeaderView`, and the window's search. The cards themselves are in `Cards.swift` (`SkillGridItem`, `FolderGridItem`, `SkillArtView`, `GlassCircleButton`). `Arrival.swift` brings them in after the onboarding, as one page that turns to face the window, and `Reflow.swift` moves them while the window is resized.

#### [Sources/Skelf/Detail.swift](Sources/Skelf/Detail.swift)

`SkillDetailView`: the artwork banner with the skill's name, the rendered `SKILL.md` without its title, and the sidebar, with Apple Intelligence's explanation (`Insight.swift`), the creator, the slash command and the details. `Markdown.swift` renders GitHub-style Markdown (`splitFrontmatter`, `renderGitHubMarkdown`); `RippleBanner.swift` (`RippleBannerView`) and `ArtworkPopup.swift` (`ArtworkPopupView`) ripple the artwork with the Metal shader in `Shaders.metal`.

#### [Sources/Skelf/MenuBar.swift](Sources/Skelf/MenuBar.swift)

The menu-bar popover: `PopoverListController` (favorites and menu-bar folders, and the same search), its top line `MenuHeadView`, `ToastWindow` and `PaintingPanel`.

#### [Sources/Skelf/LoginItem.swift](Sources/Skelf/LoginItem.swift)

Turns opening at login on and off, and takes another copy of Skelf off the login list when it stands in the way.

#### [Sources/Skelf/AppSupport.swift](Sources/Skelf/AppSupport.swift)

The shared pieces: `Palette` (a folder's or a skill's own gradient), `Sound`, `AppAppearance`, `GlobalHotKey` (⌥⌘S) and `AppSettings`, the settings kept in `UserDefaults`.

#### [Sources/Skelf/Resources](Sources/Skelf/Resources)

Runtime resources, loaded through `skelfResourceBundle`: `art-map.json` (the pool of NASA image URLs), `iso.js` and `Empty/` (the empty pages' pictures), `Icons/`, `Fonts/`, `skelf-menubar.pdf` (the menu-bar template icon) and `skelf.svg`, its source.

### Updates and Channels [SWIFT]

#### [Sources/Skelf/Updater.swift](Sources/Skelf/Updater.swift)

`Updater`: asks the GitHub Releases API for the newest release on the build's channel, downloads `Skelf.dmg`, verifies it against the release's `SHA256SUMS`, swaps the app bundle in place and relaunches.

#### [Sources/Skelf/Bundle+Skelf.swift](Sources/Skelf/Bundle+Skelf.swift)

`skelfResourceBundle` (`Bundle.module` under SwiftPM, `Bundle.main` in a `build.sh` app), `skelfShortVersion`, `skelfBuildVersion` and `ReleaseChannel`, read from the bundle's `Info.plist`.

#### [Sources/Skelf/FeatureFlags.swift](Sources/Skelf/FeatureFlags.swift)

`FeatureFlag` and `FeatureFlags.isOn`: unfinished features land on `main` dark, on by default only in the channels each flag lists.

## External Pieces

- **Claude Code's skill layouts:** the `npx skills` installer layout (`.agents/skills`, `.claude/skills` symlinks, `skills-lock.json`), the Claude config bases (`$CLAUDE_CONFIG_DIR`, `~/.claude`, `~/.config/claude`) with the plugins installed there, and projects' own `.claude/skills`. The Claude app's own skills are read from its Application Support folder.
- **NASA:** card art is public-domain imagery from images.nasa.gov, listed in `art-map.json`. Skelf isn't affiliated with or endorsed by NASA.
- **GitHub:** creators' avatars (github.com), and releases through the GitHub Releases API, each carrying `Skelf.dmg` and `SHA256SUMS`.
- **Apple Intelligence:** the on-device model behind AI search, through Foundation Models.

## Tooling

`build.sh` compiles `Sources/Skelf/*.swift` with `swiftc` into an ad-hoc-signed `Skelf.app`, writes its `Info.plist` (version, build number and channel), compiles `Shaders.metal` into `default.metallib`, and compiles the icon from `Resources/Skelf.icon` (`Skelf.icns` is the fallback without Xcode). `swift build` or Xcode (`open Package.swift`) work for development. `scripts/make-dmg.sh` packages a drag-to-Applications `Skelf.dmg` over `scripts/dmg-background.jpg`. Three scripts redraw the icons: `make-icons.sh` the app's from `Skelf.icon`, `make-ui-icons.swift` the ones in the app from `scripts/keyline-icons`, and `make-menubar-pdf.swift` the menu-bar one from `skelf.svg`. SwiftLint runs with the lenient `.swiftlint.yml`.

# Workflows

## What does finding and copying a skill look like?

1. At launch `AppDelegate` loads `SkillStore`, which walks `discoverRoots()` and reads each `SKILL.md`'s frontmatter; `SkillWatcher` watches `SkillStore.watchPaths()` and reloads on any change.
2. `PluginScanner` and `ClaudeSkillScanner` add the plugins' skills and Claude's own. `FolderStore.syncInstalled` and `autoCategorize` file the skills into a folder per creator once a creator has two or more, and what came with Claude into a folder of its own; `Favorites` gathers the starred ones.
3. The grid (`GridViewController`) or the popover (`PopoverListController`) shows them. Search matches name, description, category and creator, and asks `SkillFinder.rank` when the query reads like a sentence and few skills match.
4. Copy puts the skill's `initiator` (`/<id>`) on the pasteboard and plays a sound; the popover shows a toast.

## What does an update look like?

1. Eight seconds after launch, and once a day, `Updater.checkInBackgroundIfDue()` checks GitHub (Check for Updates calls `checkManually()`): `/releases/latest` on production, every release on the beta channel.
2. A newer version opens `UpdateWindowController` with its notes.
3. The download is verified against `SHA256SUMS` and discarded on a mismatch; then the DMG is mounted, the bundle swapped in place, and Skelf relaunches.

## What does the Development flow look like?

Features start on `main`, on short-lived branches merged by pull request; unfinished ones sit behind a `FeatureFlag`. Before a pull request: `swift build` and `./build.sh` both build, SwiftLint is clean, and anything user-facing gets a line under "Unreleased" in `CHANGELOG.md`. CI (`.github/workflows/ci.yml`) runs `swift build` and SwiftLint on `main` and `release/**`. The rules are in [CONTRIBUTING.md](CONTRIBUTING.md).

## What does the Release flow look like?

`cut-release-branch.yml` cuts `release/X.Y` from `main`, and every push to it publishes the next `vX.Y.Z-beta.N` as a GitHub pre-release (`beta.yml`). Tagging `vX.Y.Z` on the branch promotes it: `release.yml` builds with `build.sh` and `scripts/make-dmg.sh` and publishes `Skelf.dmg` and `SHA256SUMS` with the CHANGELOG section as notes. Fixes go on the oldest affected release branch and merge forward into newer ones and `main`. Builds are ad-hoc signed and not notarized. The steps are in [RELEASING.md](RELEASING.md).

# Invariants

Things the code relies on that are easy to break:

- **The version** lives only in `SKELF_VERSION` and `SKELF_BUILD` in `build.sh`, one plain line each, which the workflows rewrite and grep for. Tags, `Info.plist`, `Skelf --version` and the updater all derive from it; never edit it by hand on `main`.
- **Merges** run one way: a release branch into newer release branches, then `main`. Never `main` into a release branch. On the `build.sh` conflict, keep the target branch's higher version.
- **The updater** sees only releases that carry a `Skelf.dmg` asset, and installs nothing that doesn't match the release's `SHA256SUMS`.
- **The channel** is stamped into `Info.plist` as `SKELFReleaseChannel`. `swift build` makes no `Info.plist`, so it reports version `dev` and channel `dev`, and auto-update stays off.
- **Resources** load through `skelfResourceBundle`, so SwiftPM and `build.sh` builds both find them; a new runtime resource goes in `Sources/Skelf/Resources`, in `Package.swift`, and is copied by `build.sh`.
- **The menu-bar icon** is a vector template PDF: an SVG rasterized at runtime draws blank in the status bar against the macOS 26 SDK.
- **Commands are ids:** a skill's `id` is what follows the slash, so a plugin's skill is `<plugin>:<skill>` and never hides a standalone skill of the same name. Favorites and folders are stored by it.
- **The built-in list** in `ClaudeSkills.swift` and the Xcode list in `Origins.swift` are kept by hand; check the first against a new Claude Code release with the command in its comment.
- **Read-only:** nothing writes to a skill's files or to Claude's config. Folders, favorites and settings live only in `UserDefaults` (`dev.fulltime.skelf`), and art and avatars only in the cache.
- **Swift 5 language mode** (`swiftLanguageModes: [.v5]`, `-swift-version 5` in `build.sh`): the singletons predate Swift 6 strict concurrency.
- **Flags are temporary:** a shipped feature's `FeatureFlag` and its `FeatureFlags.isOn` branches go in the same pull request.

## License

Skelf is open source under the [GNU General Public License v3.0](LICENSE). Versions up to 1.5.3 remain under MIT, and the 1.6.0 betas under AGPL-3.0. The Skelf name and icon are not covered by the license.
