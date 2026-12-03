// Renders the HeyKiki app icon: Kiki the ghost, large, on the same dark tile as the website.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func ghost(in ctx: CGContext) {
    let p = CGMutablePath()
    // SVG path from the website mark, then shifted 2.1pt right, in a 64pt box with y pointing down.
    func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
    }
    p.move(to: CGPoint(x: 34.1, y: 5))
    curve(20.8, 5, 11.6, 14.9, 11.6, 28.6)
    p.addLine(to: CGPoint(x: 11.6, y: 49.7))
    curve(11.6, 53.2, 15.5, 55.1, 18.2, 53.0)
    p.addLine(to: CGPoint(x: 18.6, y: 52.7))
    curve(21.0, 50.9, 24.2, 50.9, 26.6, 52.7)
    p.addLine(to: CGPoint(x: 27.3, y: 53.2))
    curve(30.1, 55.3, 33.9, 55.3, 36.7, 53.2)
    p.addLine(to: CGPoint(x: 37.4, y: 52.7))
    curve(39.8, 50.9, 43.0, 50.9, 45.4, 52.7)
    p.addLine(to: CGPoint(x: 45.8, y: 53.0))
    curve(48.5, 55.1, 52.4, 53.2, 52.4, 49.7)
    p.addLine(to: CGPoint(x: 52.4, y: 28.6))
    curve(52.4, 14.9, 47.4, 5, 34.1, 5)
    p.closeSubpath()
    ctx.addPath(p)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fillPath()
    ctx.setFillColor(CGColor(red: 0x13 / 255, green: 0x13 / 255, blue: 0x16 / 255, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: 25 - 3.7, y: 27 - 3.7, width: 7.4, height: 7.4))
    ctx.fillEllipse(in: CGRect(x: 39 - 3.7, y: 27 - 3.7, width: 7.4, height: 7.4))
}

func render(_ px: Int) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
    let s = CGFloat(px)
    ctx.setFillColor(CGColor(red: 0x13 / 255, green: 0x13 / 255, blue: 0x16 / 255, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
    // The system rounds the corners. Keep the ghost large enough to read at the size of the app switcher.
    let margin = s * 0.14
    let box = s - margin * 2
    ctx.saveGState()
    ctx.translateBy(x: margin, y: margin + box)
    ctx.scaleBy(x: box / 64, y: -(box / 64))
    ghost(in: ctx)
    ctx.restoreGState()
    return rep.representation(using: .png, properties: [:])
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    if let d = render(px) { try? d.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png")) }
}
