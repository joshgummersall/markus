#!/bin/sh
# Makes macOS forget dist/Markus.app, so that files always open in the installed copy.
# Building or opening the app in dist registers it again.
cd "$(dirname "$0")/.."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u "$PWD/dist/Markus.app" 2>/dev/null || true
