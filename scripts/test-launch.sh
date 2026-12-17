#!/bin/sh
# Launches dist/Markus.app in several ways and checks that a window appears. Windows open briefly.
set -eu
cd "$(dirname "$0")/.."
app="$PWD/dist/Markus.app"
work="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$work"; scripts/unregister-build.sh' EXIT
for name in a b c d; do echo "# $name" > "$work/$name.md"; done
cat > "$work/visible.swift" <<'SWIFT'
import AppKit
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
print(windows.filter { $0["kCGWindowOwnerPID"] as? Int == Int(CommandLine.arguments[1]) && $0["kCGWindowLayer"] as? Int == 0 }.count)
SWIFT
swiftc -o "$work/visible" "$work/visible.swift"
failures=0

# check NAME SELECTED SAVED_TABS EXPECTED_TABS [FILE...]
# "a b|c" means two windows. SELECTED is the tab selected in each window that has that many.
check() {
  name="$1" selected="$2" saved="$3" expected="$4"
  shift 4
  state="$work/state"
  rm -rf "$state" && mkdir "$state"
  if [ -n "$saved" ]; then
    python3 -c 'import json, sys
work, selected, saved = sys.argv[1], int(sys.argv[2]), sys.argv[3].split("|")
print(json.dumps({"windows": [{
    "frame": f"{200 + 60 * n} 200 800 600 0 0 1512 949 ",
    "selected": min(selected, len(tabs.split()) - 1),
    "tabs": [{"path": f"{work}/{tab}.md", "scroll": 0} for tab in tabs.split()],
} for n, tabs in enumerate(saved)]}))' "$work" "$selected" "$saved" > "$state/session.json"
  fi
  open -n -a "$app" --env "MARKUS_STATE_DIR=$state" --env "MARKUS_CONFIG_DIR=$work/config" "$@"
  sleep 3
  pid="$(pgrep -n -x Markus)"
  visible="$("$work/visible" "$pid")"
  kill "$pid"
  actual="$(python3 -c 'import json, os, sys
windows = json.load(open(sys.argv[1]))["windows"]
print("|".join(" ".join(os.path.basename(t["path"])[0] + "*" * (i == w["selected"]) for i, t in enumerate(w["tabs"])) for w in windows))' "$state/session.json")"
  windows="$(echo "$expected" | tr "|" "\n" | wc -l | tr -d " ")"
  if [ "$visible" = "$windows" ] && [ "$actual" = "$expected" ]; then
    echo "pass  $name"
  else
    echo "FAIL  $name: $visible visible windows, tabs [$actual], expected [$expected]"
    failures=1
  fi
}

check "no session, no file"           0 ""      ""
check "open a file"                   0 ""      "a*"         "$work/a.md"
check "open two files"                0 ""      "a b*"       "$work/a.md" "$work/b.md"
check "restore several tabs"          1 "a b c" "a b* c"
check "restore, open a new file"      0 "a"     "a d*"       "$work/d.md"
check "restore, open a restored file" 0 "a b c" "a b c*"     "$work/c.md"
check "restore, open an earlier tab"    1 "a b"   "a* b"       "$work/a.md"
check "restore two windows"           1 "a b|c" "a b*|c*"
check "two windows, open a new file"  1 "a b|c" "a b*|c d*"  "$work/d.md"
exit "$failures"
