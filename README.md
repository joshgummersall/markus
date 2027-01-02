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

Open files from Finder, by dropping them on the window, with ⌘O (recent files) or ⇧⌘O (any file), or with `markus notes.md`. `markus notes.md:42` opens a file at the block that holds line 42, and `markus README.md#install` opens it at a heading. Markus opens Markdown files only.

A file you choose in Markus opens in the current tab, or in a new tab with Shift. A file from outside, such as from Finder or `markus`, opens in a new tab.

| Action | Keys |
|---|---|
| Back, forward | ⌘[ and ⌘], or the mouse's back and forward buttons |
| Open a link or a recent file in a new tab | ⌘-click |
| Open a link in a background tab | Middle-click |
| Reopen a closed tab | ⇧⌘T |
| New tab, new window | ⌘T, ⌘N (or drag a tab out) |
| Previous tab, next tab | ⇧⌘[ and ⇧⌘] |
| Go to a tab | ⌘1 to ⌘9 |
| Find a recent file by name or folder | ⌘O, then Return for the same tab or ⇧Return for a new tab |
| Browse for a file | ⇧⌘O, then hold Shift as you open it for a new tab |
| Find an open file by name or folder | ⌘P |
| Find, next, previous | ⌘F, ⌘G, ⇧⌘G |
| Show the outline and move into it, or hide it | ⌘B |
| Choose a theme | ⇧⌘C |
| Switch between Match System, Light and Dark | ⇧⌘A |
| Save a copy somewhere else | ⌘S |
| Open in your editor | ⌘E |

Vim-style keys also work. Press `?`, or choose Help > Keyboard Shortcuts, to see every shortcut in the app.

| Keys | Action |
|---|---|
| `j` `k`, `ctrl+d` `ctrl+u`, `ctrl+f` `ctrl+b` | Scroll a step, half a page, a page |
| `gg` `G`, `]]` `[[` | Top and bottom, next and previous heading |
| `H` `L` | Back, forward |
| `f` `F` | Follow a link by typing its label, in a background tab. After `f`, Shift with the label opens a new tab and goes to it |
| `/` `n` `N`, `esc` | Find (smart case), next, previous, clear the highlight. `ctrl+[` is also `esc` |
| `gt` `gT`, and `3gt` | Next and previous tab, go to tab 3 |
| `x` `X` | Close the tab, reopen a closed tab |
| `gO` | Show the outline and move into it |
| `ctrl+g`, `yy` | Show, copy the file's full path |
| `ctrl+j` `ctrl+k`, or `ctrl+n` `ctrl+p` | Move down and up in a picker (⌘O, ⌘P, ⇧⌘C) |
| In the outline: `f`, `tab` `shift+tab`, `gg` `G`, `return`, `esc` | Jump to a heading by typing its label, move between headings, first and last heading, jump to the heading, leave |

To print a document or save it as a PDF, choose File > Print.

Links to Markdown files open in the same tab. Web links open in your browser. Other documents open in their default app. Folders, apps and other files that could run are only shown in Finder.

A `mermaid` code block shows as a diagram, or as its source if Mermaid cannot read it. Copy copies the source. Diagrams use the theme's colors and font, so Markus ignores a `theme` set in the diagram, but keeps colors from `style` and `classDef`. Links in diagrams do not work, and Find does not search diagrams.

Scripts in documents never run. Footnotes show as plain text [for now](https://github.com/joshgummersall/markus/issues/1).

The first time you open each new version, macOS asks again whether Markus may read folders such as Documents.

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

Markus comes with Writer, modeled on iA Writer. Press ⇧⌘C to choose a theme. To keep one, set `theme` in the settings file.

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

## License

[MIT](LICENSE). Markus includes [highlight.js](Resources/web/highlight.LICENSE) (BSD 3-Clause), [Mermaid](Resources/web/mermaid.LICENSE) (MIT), [swift-cmark](https://github.com/swiftlang/swift-cmark) (BSD 2-Clause) and [TOMLDecoder](https://github.com/dduan/TOMLDecoder) (MIT).
