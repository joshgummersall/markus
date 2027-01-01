// Draws the app icon: swift scripts/icon.swift && iconutil -c icns Markus.iconset -o Resources/Markus.icns
import AppKit

let folder = URL(filePath: "Markus.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(red: 0.16, green: 0.19, blue: 0.25, alpha: 1),
               ending: NSColor(red: 0.27, green: 0.32, blue: 0.41, alpha: 1))!.draw(in: tile, angle: 90)

    guard let font = NSFont(name: "iAWriterMonoS-Bold", size: 560) else {
        fatalError("Install the icon's font first: brew install --cask font-ia-writer-mono")
    }
    let letter = NSAttributedString(string: "M", attributes: [.font: font, .foregroundColor: NSColor.white])
    let size = letter.size()
    letter.draw(at: NSPoint(x: 512 - size.width / 2, y: 560 - size.height / 2))

    NSColor(red: 0.95, green: 0.62, blue: 0.32, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 292, y: 270, width: 440, height: 44), xRadius: 22, yRadius: 22).fill()
    return bitmap.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try draw(points).write(to: folder.appending(path: "icon_\(points)x\(points).png"))
    try draw(points * 2).write(to: folder.appending(path: "icon_\(points)x\(points)@2x.png"))
}
