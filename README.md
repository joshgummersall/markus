# Markus

A fast, native Mac app for reading Markdown.

- Live reload that keeps your place
- Native tabs, with back and forward history in each tab
- Light and dark mode, and themes in plain CSS
- Find, zoom, a heading outline and highlighted code
- Read-only: ⌘E opens the file in your editor

## Install

Needs macOS 27 and the Xcode Command Line Tools (`xcode-select --install`).

```sh
scripts/install.sh
```

This builds Markus, copies it to `/Applications`, makes it the default app for Markdown files, and links the `markus` command into `~/.local/bin`. Set `MARKUS_BIN` to use another folder.

The built-in theme looks best with iA's free fonts. Without them it uses IBM Plex Mono or SF Mono.

```sh
brew install --cask font-ia-writer-quattro font-ia-writer-mono
```

## Use

Open files from Finder, by dropping them on the window, with ⌘O, or with `markus notes.md`.

| Action | Keys |
|---|---|
| Back, forward | ⌘[ and ⌘], or the mouse's back and forward buttons |
| Open a link in a background tab | ⌘-click or middle-click |
| Reopen a closed tab | ⇧⌘T |
| Go to a tab | ⌘1 to ⌘9 |
| Find, next, previous | ⌘F, ⌘G, ⇧⌘G |
| Show the outline | ⌃⌘S |
| Open in your editor | ⌘E |

Links to Markdown and text files open in the same tab. Web links open in your browser. Other documents open in their default app. Folders, apps and scripts are only shown in Finder.

Scripts in documents never run.

## Settings

⌘, opens `~/.config/markus/config.toml` in your editor, and creates it the first time. Saved changes apply immediately.

```toml
theme = "writer"
appearance = "system"   # or "light", "dark"
zoom = 1.0
editor = "default"      # or an app name, such as "VimR"
remote_images = true
```

Markus never edits this file, so it is safe to keep in chezmoi or another dotfile manager. Choices in the View menu last until you quit. Open tabs and other state are in `~/Library/Application Support/Markus`.

## Themes

Put a `.css` file in `~/.config/markus/themes/` and choose it in View > Theme. Start from [writer.css](Resources/themes/writer.css).

The [markus-theme](.claude/skills/markus-theme/SKILL.md) skill lets Claude Code make a theme from a terminal color scheme, an editor theme or a screenshot. It is available inside this repository. To use it anywhere:

```sh
ln -s "$PWD/.claude/skills/markus-theme" ~/.claude/skills/
```

## Develop

```sh
scripts/build.sh        # builds dist/Markus.app
scripts/test.sh         # runs the tests
scripts/test-launch.sh  # checks that each kind of launch shows a window
scripts/benchmark.sh    # measures the targets below
```

| Action | Target | Median |
|---|--:|--:|
| Launch to a visible document | 500 ms | 386 ms |
| Open a tab | 100 ms | 135 ms |
| Show a saved change | 100 ms | 52 ms |
| Open a 1 MB file | 1000 ms | 985 ms |

Medians of 10 runs in December 2026 on an Apple silicon Mac. Opening a tab misses its target: most of the time goes to AppKit adding the native tab, and to loading iA's fonts.

`Sources/MarkusCore` holds everything that works without a window. `Sources/Markus` is the AppKit app. `Resources/web` is the page that shows a document. See [ROADMAP.md](ROADMAP.md) for what is next.

## License

[MIT](LICENSE). Markus includes [highlight.js](Resources/web/highlight.LICENSE) (BSD 3-Clause), [swift-cmark](https://github.com/swiftlang/swift-cmark) (BSD 2-Clause) and [TOMLDecoder](https://github.com/dduan/TOMLDecoder) (MIT).
