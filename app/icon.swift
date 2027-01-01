// Draws the app icon: swift icon.swift OUTPUT.iconset
import AppKit
let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for (name, size) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                     ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = NSAffineTransform(); scale.scale(by: CGFloat(size) / 1024); scale.concat()
    NSColor(red: 0.04, green: 0.13, blue: 0.25, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()

    NSColor(red: 1, green: 0.98, blue: 0.93, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 200, y: 340, width: 624, height: 420), xRadius: 100, yRadius: 100).fill()
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: 290, y: 360)); tail.line(to: NSPoint(x: 262, y: 236)); tail.line(to: NSPoint(x: 410, y: 360)); tail.close()
    tail.fill()

    let coral = NSColor(red: 1, green: 0.37, blue: 0.23, alpha: 1)
    coral.setStroke(); coral.setFill()
    let chevron = NSBezierPath(); chevron.lineWidth = 62; chevron.lineJoinStyle = .miter
    chevron.move(to: NSPoint(x: 345, y: 655)); chevron.line(to: NSPoint(x: 475, y: 550)); chevron.line(to: NSPoint(x: 345, y: 445))
    chevron.stroke()
    NSBezierPath(rect: NSRect(x: 535, y: 435, width: 150, height: 58)).fill()
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/icon_\(name).png"))
}
