// Draws the app icon: swift scripts/icon.swift && iconutil -c icns Markus.iconset -o Resources/Markus.icns
import AppKit

let folder = URL(filePath: "Markus.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

/// The colors are from Resources/themes/markus.css.
func color(_ hex: Int) -> NSColor {
    NSColor(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: color(0x1a1a1a), ending: color(0x363636))!.draw(in: tile, angle: 90)

    // At this size the M is as wide as the bar.
    guard let font = NSFont(name: "iAWriterQuattroS-Bold", size: 662) else {
        fatalError("Install the icon's font first: brew install --cask font-ia-writer-quattro")
    }
    let letter = NSAttributedString(string: "M", attributes: [.font: font, .foregroundColor: color(0xf7f7f7)])
    letter.draw(at: NSPoint(x: 512 - letter.size().width / 2, y: 321 + font.descender))

    color(0xf0692a).setFill()
    NSBezierPath(roundedRect: NSRect(x: 292, y: 241, width: 440, height: 44), xRadius: 22, yRadius: 22).fill()
    return bitmap.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try draw(points).write(to: folder.appending(path: "icon_\(points)x\(points).png"))
    try draw(points * 2).write(to: folder.appending(path: "icon_\(points)x\(points)@2x.png"))
}
