#!/bin/sh
# Measures the performance targets in AGENTS.md, in milliseconds. Opens a window for about 10 seconds per run.
set -eu
cd "$(dirname "$0")/.."
runs="${1:-5}"
# A locked screen draws no frames, so a run would never end.
if ioreg -n Root -d1 | grep -q 'CGSSessionScreenIsLocked"=Yes'; then
  echo "Unlock the screen first." >&2
  exit 1
fi
[ -d dist/Markus.app ] || scripts/build.sh

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
block='## Section

Some *text* with `code`, a [link](https://example.com) and **bold** words to fill a line or two.

- one
- two

| A | B |
|---|---|
| 1 | 2 |

```swift
let answer = 42 // a comment
```
'
i=0
while [ "$i" -lt "$runs" ]; do
  i=$((i + 1))
  mkdir -p "$work/$i"
  printf '# Small\n\n%s\n' "$block" > "$work/$i/small.md"
  printf '# Second\n\n%s\n' "$block" > "$work/$i/second.md"
  printf '%s\n' "$block" | awk '{ text = text $0 "\n" } END { for (n = 0; n * length(text) < 1048576; n++) printf "%s", text }' > "$work/$i/large.md"
  MARKUS_BENCHMARK="$work/$i" MARKUS_STATE_DIR="$work/state-$i" MARKUS_CONFIG_DIR="$work/config" \
    dist/Markus.app/Contents/MacOS/Markus 2>/dev/null >> "$work/results"
done

for name in launch open_tab reload open_1mb; do
  awk -v name="$name" '$1 == name { print $2 }' "$work/results" | sort -n |
    awk -v name="$name" '{ v[NR] = $1 } END { printf "%-10s median %4d ms   worst %4d ms\n", name, v[int((NR + 1) / 2)], v[NR] }'
done
