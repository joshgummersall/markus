// Helper for paint-check.sh. `window <name>` prints the ID of the front on-screen Markus window
// whose title contains <name>. `ink <png>` prints the share of pixels that differ from the most
// common color, so a window that was never painted gives about 0.
import AppKit
import CoreGraphics

let arguments = CommandLine.arguments
guard arguments.count >= 3 else { exit(2) }

if arguments[1] == "window" {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    for window in list where window[kCGWindowOwnerName as String] as? String == "Markus" {
        let name = window[kCGWindowName as String] as? String ?? ""
        if window[kCGWindowLayer as String] as? Int == 0, name.contains(arguments[2]) {
            print(window[kCGWindowNumber as String] as? Int ?? 0)
            exit(0)
        }
    }
    exit(1)
}

guard let image = NSImage(contentsOfFile: arguments[2]), let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
else { print("0"); exit(1) }
let (width, height) = (cgImage.width, cgImage.height)
var pixels = [UInt8](repeating: 0, count: width * height * 4)
let context = CGContext(
    data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
var counts: [UInt32: Int] = [:]
// Skip the title bar and tab bar, and the outline, which are never blank.
let top = min(height / 6, 200), left = width / 4
for y in stride(from: top, to: height, by: 2) {
    for x in stride(from: left, to: width, by: 2) {
        let i = (y * width + x) * 4
        counts[UInt32(pixels[i]) << 16 | UInt32(pixels[i + 1]) << 8 | UInt32(pixels[i + 2]), default: 0] += 1
    }
}
let total = counts.values.reduce(0, +)
print(String(format: "%.4f", total == 0 ? 0 : 1 - Double(counts.values.max() ?? 0) / Double(total)))
