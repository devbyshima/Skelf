# Development

Everything you need to build and change Skelf.

## Requirements

- macOS 26 or later with [Xcode 26](https://developer.apple.com/xcode/) or later

Skelf is one Swift package with no third-party packages. How its files fit together is in [ARCHITECTURE.md](../ARCHITECTURE.md).

## Build

```bash
./build.sh && open Skelf.app   # the whole app, signed for this Mac only
swift build                    # checks that it compiles
open Package.swift             # opens it in Xcode
```

`swift build` makes no app bundle, so that build calls itself version `dev` and doesn't update itself.

## Scripts

```bash
./scripts/make-dmg.sh                    # the disk image, from Skelf.app
./scripts/make-icons.sh                  # the app icon's sizes, from Resources/Skelf.icon
swift scripts/make-ui-icons.swift        # the icons in the app, from scripts/keyline-icons
swift scripts/make-menubar-pdf.swift     # the menu-bar icon, from skelf.svg
```

## Command line

```bash
Skelf.app/Contents/MacOS/Skelf --version          # the version
Skelf.app/Contents/MacOS/Skelf --list             # every skill, and whether it's on
Skelf.app/Contents/MacOS/Skelf --copy <skill>     # copies its command
open Skelf.app --args --open <skill>              # opens its page
open Skelf.app --args --enter <folder>            # opens a folder
open Skelf.app --args --popover                   # opens the menu
```

## Sending a change

[CONTRIBUTING.md](../CONTRIBUTING.md) says which branch to start from and what to check first, and [RELEASING.md](../RELEASING.md) how a version goes out.
