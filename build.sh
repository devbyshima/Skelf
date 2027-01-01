#!/usr/bin/env bash
# Compile the Sources/Skelf/*.swift sources into a runnable Skelf.app bundle (no Xcode
# project). For development you can also `swift build` or open Package.swift in Xcode.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$DIR/Skelf.app"
SRCDIR="$DIR/Sources/Skelf"
RES="$DIR/Resources"
ARCH="$(uname -m)"   # arm64 on Apple Silicon

# Version — the single source of truth for the app's version. SKELF_VERSION is the public
# (marketing) version, SemVer; SKELF_BUILD is a monotonic build number, bumped each release
# build. Both are written into Info.plist below and read back at runtime by Bundle+Skelf.swift
# (skelfShortVersion / skelfBuildVersion) and surfaced via `Skelf --version`.
SKELF_VERSION="1.5.3"
SKELF_BUILD="10"

# Beta builds stamp a pre-release version without a commit, via env overrides:
#   SKELF_VERSION_OVERRIDE=1.6.0-beta.1 SKELF_CHANNEL=beta ./build.sh
# Deliberately named *_OVERRIDE, and set in `if` blocks rather than on the lines above: the two
# literal assignments above are the production source of truth that cut-release.yml rewrites and
# release.yml greps (`^SKELF_VERSION=`), so they must stay a single, plainly-matchable line each.
# SKELF_CHANNEL is production | beta | dev — it drives the updater's channel and feature flags.
if [ -n "${SKELF_VERSION_OVERRIDE:-}" ]; then SKELF_VERSION="$SKELF_VERSION_OVERRIDE"; fi
if [ -n "${SKELF_BUILD_OVERRIDE:-}" ]; then SKELF_BUILD="$SKELF_BUILD_OVERRIDE"; fi
SKELF_CHANNEL="${SKELF_CHANNEL:-production}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Skelf</string>
  <key>CFBundleDisplayName</key><string>Skelf</string>
  <key>CFBundleIdentifier</key><string>dev.fulltime.skelf</string>
  <key>CFBundleExecutable</key><string>Skelf</string>
  <key>CFBundleIconFile</key><string>Skelf</string>
  <key>CFBundleIconName</key><string>Skelf</string>
  <key>NSAccentColorName</key><string>AccentColor</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${SKELF_VERSION}</string>
  <key>CFBundleVersion</key><string>${SKELF_BUILD}</string>
  <key>SKELFReleaseChannel</key><string>${SKELF_CHANNEL}</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDocumentsFolderUsageDescription</key><string>Skelf looks for projects with skills in them.</string>
  <key>NSDesktopFolderUsageDescription</key><string>Skelf looks for projects with skills in them.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Skelf looks for projects with skills in them.</string>
</dict>
</plist>
PLIST

# App-packaging assets: the icon in its light, dark and tinted looks (Resources/Skelf.icon) and the
# app's own accent color (Resources/Assets.xcassets), compiled into Assets.car. actool ships inside
# Xcode, not the Command Line Tools, so look for it the same way as the Metal compiler below.
# Skelf.icns (drawn by scripts/make-icons.sh) is the icon for a build without Xcode.
[ -f "$RES/Skelf.icns" ] && cp "$RES/Skelf.icns" "$APP/Contents/Resources/Skelf.icns"
ASSETS="$(mktemp -d)"
for d in \
  "$(xcode-select -p 2>/dev/null)" \
  "/Applications/Xcode-beta.app/Contents/Developer" \
  "/Applications/Xcode.app/Contents/Developer"; do
  if [ -n "$d" ] && DEVELOPER_DIR="$d" xcrun -f actool >/dev/null 2>&1; then
    DEVELOPER_DIR="$d" xcrun actool "$RES/Skelf.icon" "$RES/Assets.xcassets" --compile "$ASSETS" \
      --platform macosx --minimum-deployment-target 26.0 --app-icon Skelf --accent-color AccentColor \
      --output-partial-info-plist "$ASSETS/partial.plist" >/dev/null && break
  fi
done
if [ -f "$ASSETS/Assets.car" ]; then
  cp "$ASSETS/Assets.car" "$APP/Contents/Resources/Assets.car"
  echo "Built Assets.car (icon and accent color)"
else
  echo "WARNING: no asset compiler found (install Xcode); the icon won't follow dark mode and the accent is the system's." >&2
fi
rm -rf "$ASSETS"
# Runtime resources live with the target (Sources/Skelf/Resources/) so SwiftPM/Xcode bundle
# them too (Bundle.module); build.sh copies them into Skelf.app (Bundle.main). See Bundle+Skelf.swift.
RUNRES="$SRCDIR/Resources"
# Menu-bar icon: the Skelf mark as a vector PDF template (loaded at runtime). skelf.svg is its
# source, kept in the source tree for regeneration but not bundled.
[ -f "$RUNRES/skelf-menubar.pdf" ] && cp "$RUNRES/skelf-menubar.pdf" "$APP/Contents/Resources/skelf-menubar.pdf"
# Per-skill public-domain painting map (skill id → artwork URL); optional — the app
# generates a themed fallback for any skill not listed.
[ -f "$RUNRES/art-map.json" ] && cp "$RUNRES/art-map.json" "$APP/Contents/Resources/art-map.json"

# The drawings of the empty states
cp "$RUNRES/iso.js" "$APP/Contents/Resources/iso.js"
# The icons: Keyline's, made by scripts/make-ui-icons.swift. Icon.swift reads them.
cp -R "$RUNRES/Icons" "$APP/Contents/Resources/Icons"
cp -R "$RUNRES/Fonts" "$APP/Contents/Resources/Fonts"
cp -R "$RUNRES/Empty" "$APP/Contents/Resources/Empty"

# SwiftUI uses external macros (@State, @Bindable, …) whose compiler plugin
# (libSwiftUIMacros.dylib) ships only inside Xcode, NOT the Command Line Tools.
# Find a plugin dir that has it and feed it to swiftc via -plugin-path so the
# SwiftUI navigation/toolbar code compiles. (AppKit-only code never needs this.)
PLUGIN_DIR=""
for d in \
  "$(xcode-select -p 2>/dev/null)/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins" \
  "/Applications/Xcode-beta.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins" \
  "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"; do
  if [ -f "$d/libSwiftUIMacros.dylib" ]; then PLUGIN_DIR="$d"; break; fi
done
PLUGIN_ARGS=()
if [ -n "$PLUGIN_DIR" ]; then
  PLUGIN_ARGS=(-plugin-path "$PLUGIN_DIR")
  echo "SwiftUI macros plugin: $PLUGIN_DIR"
else
  echo "WARNING: libSwiftUIMacros.dylib not found (need Xcode installed); SwiftUI @State code may fail to compile." >&2
fi

echo "Compiling ($ARCH)…"
swiftc -O -swift-version 5 -parse-as-library \
  -target "${ARCH}-apple-macosx26.0" \
  "${PLUGIN_ARGS[@]}" \
  "$SRCDIR"/*.swift \
  -o "$APP/Contents/MacOS/Skelf"

# Compile the SwiftUI Metal shaders (Shaders.metal) into the app's default.metallib so
# SwiftUI's ShaderLibrary can load them at runtime (the ripple effect on the artwork popup).
# swiftc above only compiles *.swift; the .metal file needs the Metal toolchain, which ships
# inside Xcode but NOT the Command Line Tools. When `xcode-select` points at the CLT (common on
# dev machines), a bare `xcrun metal` can't find the compiler — so probe for a Developer dir that
# has it (the active one first, so CI's full Xcode is used unchanged), then run metal under it.
METAL_SRC="$SRCDIR/Shaders.metal"
if [ -f "$METAL_SRC" ]; then
  METAL_DEV_DIR=""
  for d in \
    "$(xcode-select -p 2>/dev/null)" \
    "/Applications/Xcode-beta.app/Contents/Developer" \
    "/Applications/Xcode.app/Contents/Developer"; do
    if [ -n "$d" ] && DEVELOPER_DIR="$d" xcrun -sdk macosx -f metal >/dev/null 2>&1; then
      METAL_DEV_DIR="$d"; break
    fi
  done
  if [ -z "$METAL_DEV_DIR" ]; then
    echo "WARNING: no Metal toolchain found (install Xcode); the ripple effect will be inert." >&2
  elif DEVELOPER_DIR="$METAL_DEV_DIR" xcrun -sdk macosx metal -o "$DIR/Skelf.air" -c "$METAL_SRC" \
       && DEVELOPER_DIR="$METAL_DEV_DIR" xcrun -sdk macosx metallib "$DIR/Skelf.air" -o "$APP/Contents/Resources/default.metallib"; then
    echo "Built default.metallib (Metal shaders, via $METAL_DEV_DIR)"
  else
    echo "WARNING: Metal shader compile failed; the ripple effect will be inert." >&2
  fi
  rm -f "$DIR/Skelf.air"
fi

# Ad-hoc sign so the locally-built app launches cleanly. Skelf is a single binary, so --deep
# is unnecessary (and Apple deprecates it for signing). Released builds are also ad-hoc/unsigned;
# see the README "Install" section for the macOS first-launch (Gatekeeper) approval step.
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $APP"
