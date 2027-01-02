<p align="center"><img src="docs/images/icon.png" width="128" alt="The Markus icon"></p>

<h1 align="center">Markus</h1>

<p align="center">A fast, native Mac app for reading Markdown.</p>

<p align="center"><a href="#install">Install</a> · <a href="#use">Use</a> · <a href="#settings">Settings</a> · <a href="#themes">Themes</a></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/document-dark.webp">
  <img src="docs/images/document-light.webp" alt="A document in Markus, with tabs, the outline, a task list, highlighted code and a table">
</picture>

- Live reload that keeps your place
- Native tabs, with back and forward history in each tab
- Light and dark mode, and themes in plain CSS
- Find, zoom, a heading outline that follows your place, and highlighted code blocks
- [Mermaid](https://mermaid.js.org) diagrams, in the colors of the theme
- YAML front matter shown as a code block above the document
- Read-only: ⌘E opens the file in your editor

<table>
<tr>
<td width="50%">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/diagram-dark.webp">
  <img src="docs/images/diagram-light.webp" alt="A Mermaid sequence diagram in Markus">
</picture>

</td>
<td width="50%">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/links-dark.webp">
  <img src="docs/images/links-light.webp" alt="A list of links in Markus, each with a letter to type">
</picture>

</td>
</tr>
<tr>
<td align="center">Mermaid diagrams match the theme</td>
<td align="center">Press <code>f</code>, then type a label, to follow a link</td>
</tr>
</table>

## Install

Needs macOS 15 or later on Apple silicon.

```sh
brew install --cask joshgummersall/markus/markus
markus --make-default   # optional: open Markdown files in Markus by default
```

To update, run `brew upgrade --cask markus`. If you installed Markus another way before, add `--force` to the first command to replace it.

Markus looks best with iA's free fonts. Without them it uses IBM Plex Mono or SF Mono.

```sh
brew install --cask font-ia-writer-quattro font-ia-writer-mono
```

## Use

Open files from Finder, by dropping them on the window, or with `markus notes.md`. `markus notes.md:42` opens a file at line 42, and `markus README.md#install` opens it at a heading.

| Keys | Action |
|---|---|
| ⌘O, ⌘P | Find a recent file, or an open one |
| ⌘F or `/` | Find in the document |
| ⌘B | Show the outline |
| ⇧⌘C | Choose a theme |
| ⌘E | Open in your editor |
| `j` `k`, `gg` `G`, `]]` `[[` | Move as in Vim |
| `f` | Follow a link by typing its label |

Press `?` to see every shortcut.

Scripts in documents never run. Footnotes show as plain text [for now](https://github.com/joshgummersall/markus/issues/1). The first time you open each new version, macOS asks again whether Markus may read folders such as Documents.

## With coding agents

To let an agent show you a file, add this to your `CLAUDE.md` or `AGENTS.md`:

```md
To show the user a Markdown file, run `markus <path>[:line]`, or `markus <path>#heading` to open at a heading.
Markus opens Markdown only. Run `markus --help` for the forms.
```

## Settings

⌘, opens `~/.config/markus/config.toml` in your editor, and creates it the first time. Saved changes apply immediately.

```toml
editor = "default"      # or an app name, such as "VimR"
remote_images = true

[view]
theme = "writer"        # or the name of your own theme
appearance = "system"   # or "light", "dark"
zoom = 1.0
outline = false         # true shows the outline in each new tab
smooth = true           # false makes keys jump instead of glide

[fonts]
base = "Charter, Georgia, serif"                # optional: replaces the theme's text font
mono = "JetBrains Mono, Menlo, monospace"       # optional: replaces the code font
```

Keys must come before the first `[table]` header, or they belong to that table. `base` and `mono` are lists of font names, like a CSS `font-family`. Markus uses the first one you have installed, in the document, the outline and the home page. Without them, the theme's fonts apply, and Writer uses iA's.

Markus never edits this file, so it is safe to keep in chezmoi or another dotfile manager. Choices in the View menu last until you quit. Open tabs and other state are in `~/Library/Application Support/Markus`.

## Themes

Markus comes with Writer, modeled on [iA Writer](https://ia.net/writer). Press ⇧⌘C to choose a theme. To keep one, set `theme` in the settings file.

To add your own, put a `.css` file in `~/.config/markus/themes/`. Start from [writer.css](Resources/themes/writer.css). A theme needs only colors; the typography comes from [base.css](Resources/web/base.css) unless the theme changes it. Markus does not load a theme that uses `url()` for anything but `data:`, because such a theme could send details of your documents to a server.

The [markus-theme](.claude/skills/markus-theme/SKILL.md) skill lets Claude Code make a theme from a terminal color scheme, an editor theme or a screenshot. It is available inside this repository. To use it anywhere:

```sh
ln -s "$PWD/.claude/skills/markus-theme" ~/.claude/skills/
```

## Develop

Needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
scripts/install.sh      # builds, installs to /Applications and ~/.local/bin, and sets the default app
scripts/build.sh        # builds dist/Markus.app
scripts/test.sh         # runs the tests
scripts/test-launch.sh  # checks that each kind of launch shows a window
scripts/benchmark.sh    # measures the performance targets in AGENTS.md
```

To release, set `VERSION`, commit, and push a matching tag such as `v0.2.0`. GitHub Actions builds the app, publishes it, and updates the [Homebrew tap](https://github.com/joshgummersall/homebrew-markus).

`Sources/MarkusCore` holds everything that works without a window. `Sources/Markus` is the AppKit app. `Resources/web` is the page that shows a document. See [ROADMAP.md](ROADMAP.md) for what is next.

## Credits

The design of Markus is inspired by [iA Writer](https://ia.net/writer), a lovely app for writing Markdown. Markus is not affiliated with iA.

## License

[MIT](LICENSE). Markus includes [highlight.js](Resources/web/highlight.LICENSE) (BSD 3-Clause), [Mermaid](Resources/web/mermaid.LICENSE) (MIT), [swift-cmark](https://github.com/swiftlang/swift-cmark) (BSD 2-Clause) and [TOMLDecoder](https://github.com/dduan/TOMLDecoder) (MIT).
