# Markus

## Try a change

`scripts/test.sh` runs the tests. `scripts/build.sh` builds `dist/Markus.app`. The installed app has the same bundle ID, so quit it first (`osascript -e 'quit app "Markus"'`), then `open -a "$PWD/dist/Markus.app" README.md`.

`scripts/paint-check.sh` types into `dist/Markus.app` to check that long search jumps, Esc and tab switches leave no blank window. Run it after `scripts/build.sh`, with no other Markus open and the machine idle. It stops if Markus is not the front app.

The test web view is never on screen, so it draws no frames: code that waits on `requestAnimationFrame` must give tests a way to finish at once (see `finishGlide` in `Resources/web/page.js`).

## Keep commands fast

Run every check you normally would, just as often. Save time in how you run them:

- Run independent slow commands at the same time, in one tool call. `scripts/test.sh` (about 15 seconds) already runs its suites in parallel.
- Do not run `scripts/test.sh` and `scripts/build.sh` at the same time: both use `.build`, and SwiftPM locks it.
- Run `scripts/paint-check.sh` and `scripts/benchmark.sh` alone. Other work on the machine spoils their results.
- Make a new check or measuring script finish in about a minute, unless a reliable answer needs longer.

## Performance

`scripts/benchmark.sh` measures these targets. It opens a window for about 10 seconds per run.

| Action | Target | Median |
|---|--:|--:|
| Launch to a visible document | 500 ms | 386 ms |
| Open a tab | 100 ms | 135 ms |
| Show a saved change | 100 ms | 52 ms |
| Open a 1 MB file | 1000 ms | 985 ms |

Medians of 10 runs in December 2026 on an Apple silicon Mac. Opening a tab misses its target: most of the time goes to AppKit adding the native tab, and to loading iA's fonts.

## Release

Release only when the user asks.

1. Pass `scripts/test.sh`.
2. Bump `VERSION`: patch for fixes and small changes, minor for a new feature.
3. Commit everything as one commit titled `<what changed>, and release X.Y.Z`. The body lists each change a reader would notice, as `- ` bullets in plain words.
4. Push `main`, then tag: `git tag vX.Y.Z && git push origin vX.Y.Z`. The tag must equal `v` + `VERSION`.
5. The tag starts `.github/workflows/release.yml`, which tests, builds, publishes the GitHub release and updates the Homebrew tap. Watch it to the end: `gh run watch "$(gh run list --workflow release.yml --limit 1 --json databaseId --jq '.[0].databaseId')" --exit-status`.

Users update with `brew upgrade --cask markus`.
