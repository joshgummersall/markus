"""Checks a Markus theme for missing variables and low contrast: python3 check.py THEME.css"""
import re
import sys

OTHER = "font-body font-heading font-mono font-size line-height content-width".split()
COLORS = ("bg fg muted link border code-bg selection hl-comment hl-keyword hl-string hl-number "
          "hl-function hl-type hl-variable hl-addition hl-deletion").split()


def variables(css):
    return dict(re.findall(r"--([\w-]+)\s*:\s*([^;}]+?)\s*[;}]", css))


def luminance(color):
    digits = color.lstrip("#")
    if len(digits) == 3:
        digits = "".join(d * 2 for d in digits)
    channels = [int(digits[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def check(css):
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
    parts = re.split(r"@media\s*\(\s*prefers-color-scheme:\s*dark\s*\)", css, maxsplit=1)
    light = variables(parts[0])
    problems = [f"--{name} is missing" for name in OTHER if name not in light]
    if len(parts) == 1:
        problems.append("there is no dark version")
    for mode, values in zip(("light", "dark"), [light] + [variables(part) for part in parts[1:]]):
        usable = {}
        for name in COLORS:
            if name not in values:
                problems.append(f"{mode}: --{name} is missing")
            elif not re.fullmatch(r"#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})", values[name]):
                problems.append(f"{mode}: --{name} must be a hex color, such as #1a2b3c")
            else:
                usable[name] = values[name]
        pairs = [("fg", "bg", 7), ("muted", "bg", 4.5), ("link", "bg", 4.5), ("fg", "selection", 4.5), ("fg", "code-bg", 7)]
        pairs += [(name, "code-bg", 4.5) for name in COLORS if name.startswith("hl-")]
        for text, back, minimum in pairs:
            if text in usable and back in usable:
                ratio = contrast(usable[text], usable[back])
                if ratio < minimum:
                    problems.append(f"{mode}: --{text} on --{back} has contrast {ratio:.1f}; it needs {minimum}")
    return problems


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    with open(sys.argv[1], encoding="utf-8") as file:
        found = check(file.read())
    print("\n".join(found) or "The theme passes.")
    sys.exit(bool(found))
