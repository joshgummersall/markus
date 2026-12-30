#!/bin/sh
# Builds dist/Markus.app. Needs only the Xcode Command Line Tools.
set -eu
cd "$(dirname "$0")/.."

# SwiftPM records the oldest macOS as the SDK, and AppKit then gives the app an old look and behavior.
oldest="$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)"
swift build -c release --product Markus \
  -Xlinker -platform_version -Xlinker macos -Xlinker "$oldest" -Xlinker "$(xcrun --show-sdk-version)"
app=dist/Markus.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Markus" "$app/Contents/MacOS/"
cp -R Resources/web Resources/themes Resources/bin Resources/Markus.icns "$app/Contents/Resources/"
sed "s/VERSION/$(cat VERSION)/" Resources/Info.plist > "$app/Contents/Info.plist"
# The hardened runtime keeps other programs from loading code into Markus.
codesign --force --options runtime --sign - "$app"
scripts/unregister-build.sh
echo "Built $app"
