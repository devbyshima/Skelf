# Privacy

Skelf has no account, no analytics and no telemetry. It reads skills from your disk and keeps what you do with them on your Mac.

## What leaves your Mac

Skelf uses the network for three things:

- **Pictures of space**, from NASA (`images-assets.nasa.gov`). Turn them off with **Space Pictures** in **Settings ▸ Appearance**.
- **Creators**, from `github.com`: their picture, and a check that a skill's page exists. GitHub sees which pages are asked for.
- **Updates**, from GitHub Releases. Each download is checked against its published checksum before it's installed. Turn the check off in **Settings ▸ Updates**.

The text of a skill is never sent anywhere. Search by need and the explanations use Apple Intelligence on your Mac.

## What stays on it

| What | Where |
| :-- | :-- |
| Pictures | `~/Library/Caches/dev.fulltime.skelf` |
| Folders, favorites and settings | `UserDefaults`, under `dev.fulltime.skelf` |

Skelf never writes to a skill or to Claude's settings, with one exception: when you delete a skill, its files go to the Trash and the entries that name it are removed. For a plugin's skill, it asks to uninstall the plugin.

## Permissions

macOS may ask whether Skelf can read your Documents, Desktop or Downloads folder. It does so only when you search your home folder or add a folder there.
