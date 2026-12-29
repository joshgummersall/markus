---
name: markus-theme
description: Create or change a theme for Markus, the Markdown viewer. Use when the user wants a Markus theme, including one based on a terminal color scheme (Ghostty, iTerm, Alacritty, Kitty), an editor theme (VS Code, Vim), a screenshot, a website or a description.
---

# Markus theme

A theme is one CSS file in `~/.config/markus/themes/`. Its file name without `.css` is its name. Markus applies changes to the file as soon as it is saved.

## Steps

1. **Read the source.** Find the actual color values in the scheme file. For a screenshot, sample or estimate them and tell the user that they are estimates.
2. **Read the built-in theme** for a complete example: `Resources/themes/writer.css` in the Markus repository, or `/Applications/Markus.app/Contents/Resources/themes/writer.css`.
3. **Write the theme** to `~/.config/markus/themes/<name>.css`. Use lowercase words joined by hyphens. If the file exists, ask before you replace it.
4. **Check it:** run `python3 check.py <file>` from this skill's folder. Fix every problem it reports.
5. **Tell the user how to use it.** Choose it in View > Theme to try it, then set `theme = "<name>"` under `[view]` in `~/.config/markus/config.toml` to keep it. Markus never edits that file. Change it yourself only if the user asks. If the user keeps dotfiles in chezmoi, mention `chezmoi add` for the new file.

## Variables

Set every color in `:root`, as a hex value. Set them all again inside `@media (prefers-color-scheme: dark) { :root { … } }`.

| Variable | Use |
|---|---|
| `--bg`, `--fg` | Page and text |
| `--muted` | Quotes, footnotes and other quiet text |
| `--link`, `--accent` | Link text; link underlines and the line beside quotes |
| `--border`, `--selection` | Rules and table lines; selected text |
| `--code-bg` | Code background: close to `--bg`, but visible |
| `--hl-comment`, `--hl-keyword`, `--hl-string`, `--hl-number`, `--hl-function`, `--hl-type`, `--hl-variable` | Code colors |
| `--hl-addition`, `--hl-deletion` | Diffs |

Typography is optional, because `Resources/web/base.css` supplies it. Set it only if the user asks for different type or the source has a distinct one:

| Variable | Use |
|---|---|
| `--font-body`, `--font-heading`, `--font-mono` | Font lists. End each with a system font, such as `ui-serif`, `system-ui` or `ui-monospace`. |
| `--font-size`, `--line-height`, `--content-width` | `16px` to `19px`; `1.5` to `1.75`; a width that gives about 60 to 75 characters in a line |

Mermaid diagrams take their colors from the variables above. To change one, set a Mermaid variable such as `--mermaid-primaryColor` (boxes) or `--mermaid-lineColor`. The list is `DIAGRAM_STYLE` in `Resources/web/page.js`.

After the variables, a theme may add ordinary CSS rules. Content is inside `<article>`. Keep these rules few. Markus refuses a theme that uses `url()`, `src()`, `image()` or `image-set()` for anything but `url(data:…)`, so do not use web fonts or other outside files.

## Color mapping

| Terminal color | Variable |
|---|---|
| background, foreground, selection background | `--bg`, `--fg`, `--selection` |
| bright black (8) | `--muted`, `--hl-comment` |
| blue (4) | `--link`, `--accent`, `--hl-function` |
| magenta (5) | `--hl-keyword` |
| green (2) | `--hl-string`, `--hl-addition` |
| yellow (3) | `--hl-type` |
| cyan (6) | `--hl-variable` |
| red (1) | `--hl-deletion` |
| bright yellow (11) or orange | `--hl-number` |

For an editor theme, use its own choices for each kind of token instead.

## Light and dark

Always supply both. If the source has a matching variant, such as Solarized Light and Dark, use it. Otherwise derive it: keep each hue, swap the lightness of the background and text, and then darken or lighten the other colors until they pass the check. Terminal colors are often too faint for long reading, so adjust lightness before hue. Tell the user which version you derived.
