#!/bin/sh
# Looks for windows that stay blank after jumps and tab switches. Run it with the machine idle:
# it types into Markus, and stops if Markus is not the front app, so keys never reach another app.
# Usage: scripts/paint-check.sh   (builds nothing; test `dist/Markus.app`, so run build.sh first)
set -eu
cd "$(dirname "$0")/.."
app="$PWD/dist/Markus.app"
work="$(mktemp -d)"
# Quits only the copy in dist, found by its path, so that an installed Markus is never touched.
quit_ours() { pkill -f "$app/Contents/MacOS/Markus" >/dev/null 2>&1 || true; }
trap 'quit_ours; rm -rf "$work"' EXIT
if pgrep -x Markus >/dev/null; then echo "Quit Markus first: this script types into it."; exit 2; fi
swiftc -O scripts/paint-check.swift -o "$work/check" 2>/dev/null

# A tall document with a marker in every 20th section, and five more to switch between.
awk 'BEGIN { for (i = 0; i < 300; i++) {
  printf "## Section %d\n\n", i
  for (j = 0; j < 6; j++) printf "Lorem ipsum dolor sit amet, consectetur adipiscing elit.%s\n\n", (i % 20 == 0 && j == 0) ? " MARKER" : ""
  printf "| a | b |\n|---|---|\n| 1 | 2 |\n\n```\ncode %d\n```\n\n", i } }' > "$work/tall.md"
for n in 1 2 3 4 5; do cp "$work/tall.md" "$work/other$n.md"; done

keys() { osascript -e "tell application \"System Events\" to tell process \"Markus\" to $1"; }
front() { osascript -e 'tell application "System Events" to get name of first process whose frontmost is true'; }
failures=0
check() { # name, window title
  id="$("$work/check" window "$2")" || { echo "FAIL  $1: no window"; failures=$((failures + 1)); return; }
  screencapture -x -o -l"$id" "$work/shot.png"
  ink="$("$work/check" ink "$work/shot.png")"
  if [ "$(echo "$ink > 0.01" | bc)" = 1 ]; then echo "ok    $1 (ink $ink)"; else echo "FAIL  $1 (ink $ink)"; failures=$((failures + 1)); fi
}
guard() { [ "$(front)" = Markus ] || { echo "Markus is not the front app, so stopping before typing."; exit 2; }; }

# Its own state folder keeps these tabs out of the real session, and old tabs out of this check.
open -a "$app" --env MARKUS_STATE_DIR="$work/state" "$work/tall.md"; sleep 4
for _ in 1 2 3 4 5 6; do osascript -e 'tell application "Markus" to activate' 2>/dev/null || true; sleep 1; [ "$(front)" = Markus ] && break; done
guard

keys 'keystroke "/"'; sleep 0.3; keys 'keystroke "MARKER"'; sleep 0.3; keys 'key code 36'; sleep 1
check "search, first match" tall.md
for step in N n N n n n; do guard; keys "keystroke \"$step\""; sleep 1; check "jump $step" tall.md; done
guard; keys 'key code 53'; sleep 1; check "Esc after search" tall.md

for n in 1 2 3 4 5; do open -a "$app" "$work/other$n.md"; sleep 1.5; done
for round in 1 2; do
  for n in 5 4 3 2 1; do
    guard; keys 'keystroke "{" using {command down, shift down}'; sleep 1.2
    check "tab switch, round $round" ".md"
  done
done
[ "$failures" = 0 ] && echo "All frames painted." || { echo "$failures blank frames."; exit 1; }
