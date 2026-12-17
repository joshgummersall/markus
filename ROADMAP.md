# Roadmap

Deferred from the first version, in no fixed order.

## Markdown
- **Footnotes.** Off for now, because the Markdown library can crash on them. See [issue 1](https://github.com/joshgummersall/markus/issues/1).
- **Mermaid diagrams.** Load the library only for documents that use it.
- **LaTeX math.** Same condition.
- **`[[wikilinks]]`.** Decide how to find the target: same folder, or a configured root.

## App
- **Folder sidebar.** Open a folder and browse its files.
- **Print and PDF export.** Needs print styles and good page breaks.
- **Editing.** Markus is read-only for now. Editing would add unsaved changes, undo and save conflicts.

## Integration
- **Rex block.** Show a document inside Rex as a block, once Rex has an API for it. `MarkusCore` and `Page` do not depend on Markus's windows or tabs, so they are the parts to reuse.

## Distribution
- **Homebrew.** Start with a personal tap that builds from source. It needs only the Command Line Tools.
- **Signing and notarization.** Needed for a prebuilt download. Requires a paid Apple developer account.
- **Older macOS versions and Intel Macs.** Markus currently needs macOS 27 and is tested only on Apple silicon.
