import AppKit
import MarkusCore

/// The colors and font of a theme that native views use. Whatever the theme does not give, or the Mac
/// does not have, is the system's.
struct ThemeColors {
    var background, foreground, muted, border, codeBackground, accent: NSColor
    /// The first installed font of the theme's body font.
    private var family: String?

    /// The settings that every theme starts from, such as the fonts. A theme may replace them.
    private static let base = (try? String(contentsOf: Paths.resources.appending(path: "web/base.css"), encoding: .utf8)) ?? ""

    init(css: String, dark: Bool) {
        let values = Theme.variables(in: Self.base, dark: dark).merging(
            Theme.variables(in: css, dark: dark), uniquingKeysWith: { $1 })
        func color(_ name: String, _ fallback: NSColor) -> NSColor {
            guard let rgb = values[name].flatMap(Theme.rgb(hex:)) else { return fallback }
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        }
        background = color("--bg", .windowBackgroundColor)
        foreground = color("--fg", .labelColor)
        muted = color("--muted", .secondaryLabelColor)
        border = color("--border", .separatorColor)
        codeBackground = color("--code-bg", .controlBackgroundColor)
        accent = color("--accent", .controlAccentColor)
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        family = values["--font-body"].flatMap { Theme.fontFamilies(in: $0).first(where: installed.contains) }
    }

    func font(size: CGFloat, weight: Int = 5) -> NSFont {
        family.flatMap { NSFontManager.shared.font(withFamily: $0, traits: [], weight: weight, size: size) }
            ?? .systemFont(ofSize: size, weight: weight > 5 ? .medium : .regular)
    }
}
