// Writes the app icon set: xcrun swift make-icon.swift MergeBell/Assets.xcassets/AppIcon.appiconset
import AppKit

// Keep in sync with strokeMergeRequest in MergeBell/Icon.swift.
func strokeMergeRequest(in rect: NSRect, lineWidth: CGFloat) {
    let scale = rect.width / 24
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: rect.minX + x * scale, y: rect.maxY - y * scale)
    }
    func circle(_ x: CGFloat, _ y: CGFloat) -> NSRect {
        NSRect(x: rect.minX + (x - 2.3) * scale, y: rect.maxY - (y + 2.3) * scale, width: 4.6 * scale, height: 4.6 * scale)
    }

    let path = NSBezierPath()
    path.lineWidth = lineWidth * scale
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.appendOval(in: circle(6, 6))
    path.appendOval(in: circle(6, 18))
    path.appendOval(in: circle(18, 18))
    path.move(to: point(6, 8.3))
    path.line(to: point(6, 15.7))
    path.move(to: point(18, 15.7))
    path.appendArc(from: point(18, 7), to: point(15, 7), radius: 3 * scale)
    path.line(to: point(11, 7))
    path.move(to: point(13, 4.8))
    path.line(to: point(10.8, 7))
    path.line(to: point(13, 9.2))
    path.stroke()
}

func renderIcon(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: 1024, height: 1024)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(srgbRed: 0.847, green: 0.353, blue: 0.188, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()
    NSColor.white.setStroke()
    strokeMergeRequest(in: NSRect(x: 244, y: 244, width: 536, height: 536), lineWidth: 1.8)
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try! renderIcon(pixels: size * scale).write(to: folder.appending(path: name))
        images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(size)x\(size)"])
    }
}

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: folder.appending(path: "Contents.json"))
