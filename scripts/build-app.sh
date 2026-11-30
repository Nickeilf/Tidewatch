#!/bin/bash
# Builds Tidewatch.app into ./build.
#
#   scripts/build-app.sh              # build for this Mac
#   scripts/build-app.sh --universal  # Apple silicon + Intel
#   scripts/build-app.sh --zip        # also write build/Tidewatch-<version>.zip
#   scripts/build-app.sh --install    # also copy to ~/Applications
#
# VERSION defaults to the latest git tag (without the leading "v"), or 0.1.0.
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=0 ZIP=0 INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=1 ;;
    --zip) ZIP=1 ;;
    --install) INSTALL=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

ARCH_FLAGS=()
[[ $UNIVERSAL == 1 ]] && ARCH_FLAGS=(--arch arm64 --arch x86_64)
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

APP=build/Tidewatch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Tidewatch" "$APP/Contents/MacOS/Tidewatch"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Tidewatch</string>
  <key>CFBundleDisplayName</key><string>Tidewatch</string>
  <key>CFBundleIdentifier</key><string>app.tidewatch.Tidewatch</string>
  <key>CFBundleExecutable</key><string>Tidewatch</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
  <key>NSAppleEventsUsageDescription</key><string>Tidewatch selects the Terminal or iTerm2 tab running an agent when you click its thread.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature: enough to run locally. Not notarized.
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP (version $VERSION)"

if [[ $ZIP == 1 ]]; then
  ZIP_PATH="build/Tidewatch-${VERSION}.zip"
  rm -f "$ZIP_PATH"
  ditto -c -k --keepParent "$APP" "$ZIP_PATH"
  echo "Wrote $ZIP_PATH"
fi

if [[ $INSTALL == 1 ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Tidewatch.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "Installed to ~/Applications/Tidewatch.app"
fi
