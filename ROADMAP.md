# Roadmap

Deferred from the first version, in no fixed order.

## Markdown
- **Footnotes.** Off for now, because the Markdown library can crash on them. See [issue 1](https://github.com/joshgummersall/markus/issues/1).
- **Find in diagrams.** A diagram is an image, so Find skips its text.
- **LaTeX math.** Load the library only for documents that use it, as for Mermaid.
- **`[[wikilinks]]`.** Decide how to find the target: same folder, or a configured root.

## Integration
- **Rex block.** Show a document inside Rex as a block, and open Markdown files from Rex's file browser. Rex showed its [first custom blocks](https://www.youtube.com/watch?v=0alUVbKHQbw) in December 2026, but they draw only on a monospace grid, and the Block SDK is not public. Start when the SDK is public and supports graphical blocks.
  - `MarkusCore` and `Page` do not depend on Markus's windows or tabs, so they are the parts to reuse. How much of `Page` carries over depends on whether a graphical block is HTML, a native view or Rex's own drawing API.
  - Blocks can offer methods to agents, such as the current heading, the selection, or going to a line.
  - Blocks seem to run on the server's machine. If so, showing files from a Linux host needs `MarkusCore` to build there.

## Distribution
- **Signing and notarization.** Would let macOS remember folder access between versions. Requires a paid Apple developer account.
