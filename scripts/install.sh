#!/bin/sh
# Builds Markus, installs it, and makes it the default app for Markdown files.
set -eu
cd "$(dirname "$0")/.."

if pgrep -xq Markus; then
  echo "Quit Markus, then run this again." >&2
  exit 1
fi
scripts/build.sh
rm -rf /Applications/Markus.app
cp -R dist/Markus.app /Applications/
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Markus.app

bin="${MARKUS_BIN:-$HOME/.local/bin}"
mkdir -p "$bin"
ln -sf /Applications/Markus.app/Contents/Resources/bin/markus "$bin/markus"
echo "Installed /Applications/Markus.app and $bin/markus"

echo "macOS may now ask you to confirm Markus as the default app for Markdown."
/Applications/Markus.app/Contents/MacOS/Markus --make-default
