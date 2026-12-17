#!/bin/sh
# Runs the tests. Extra arguments go to `swift test`.
set -eu
cd "$(dirname "$0")/.."
# Without full Xcode, SwiftPM does not always find the Testing macros by itself.
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$plugins" ]; then
  set -- -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
fi
exec swift test "$@"
