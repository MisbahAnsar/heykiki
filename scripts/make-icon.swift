// Renders the HeyKiki app icon (black pill on a dark squircle) into an .iconset folder.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let bg = NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(colors: [NSColor(white: 0.20, alpha: 1), NSColor(white: 0.07, alpha: 1)])?.draw(in: bg, angle: -90)
    let pill = NSBezierPath(roundedRect: NSRect(x: s * 0.24, y: s * 0.56, width: s * 0.52, height: s * 0.14), xRadius: s * 0.07, yRadius: s * 0.07)
    NSColor.black.setFill(); pill.fill()
    NSColor(white: 1, alpha: 0.12).setStroke(); pill.lineWidth = max(1, s * 0.004); pill.stroke()
    NSColor(red: 0.12, green: 0.84, blue: 0.38, alpha: 1).setFill()
    for i in 0..<3 {
        let h = s * [0.05, 0.08, 0.06][i]
        NSBezierPath(roundedRect: NSRect(x: s * (0.62 + Double(i) * 0.028), y: s * 0.63 - h / 2, width: s * 0.016, height: h), xRadius: s * 0.008, yRadius: s * 0.008).fill()
    }
    NSColor(white: 0.35, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.29, y: s * 0.595, width: s * 0.07, height: s * 0.07), xRadius: s * 0.015, yRadius: s * 0.015).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    if let d = render(px) { try? d.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png")) }
}
