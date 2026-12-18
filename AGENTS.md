# Markus

## Try a change

`scripts/test.sh` runs the tests. `scripts/build.sh` builds `dist/Markus.app`. The installed app has the same bundle ID, so quit it first (`osascript -e 'quit app "Markus"'`), then `open -a "$PWD/dist/Markus.app" README.md`.

The test web view is never on screen, so it draws no frames: code that waits on `requestAnimationFrame` must give tests a way to finish at once (see `finishGlide` in `Resources/web/page.js`).

## Release

Release only when the user asks.

1. Pass `scripts/test.sh`.
2. Bump `VERSION`: patch for fixes and small changes, minor for a new feature.
3. Commit everything as one commit titled `<what changed>, and release X.Y.Z`. The body lists each change a reader would notice, as `- ` bullets in plain words.
4. Push `main`, then tag: `git tag vX.Y.Z && git push origin vX.Y.Z`. The tag must equal `v` + `VERSION`.
5. The tag starts `.github/workflows/release.yml`, which tests, builds, publishes the GitHub release and updates the Homebrew tap. Watch it to the end: `gh run watch "$(gh run list --workflow release.yml --limit 1 --json databaseId --jq '.[0].databaseId')" --exit-status`.

Users update with `brew upgrade --cask markus`.
