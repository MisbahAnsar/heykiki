#!/usr/bin/env swift
import AppKit

// HeyKiki DMG background: sunrise wash, arrow from the app icon to Applications.
// 540×360 points at @2x (1080×720 px, 144 dpi): the size of the DMG window content in scripts/make-dmg.sh.
// Drawn into an explicit bitmap so the pixel size does not depend on the screen of the Mac running it.
let points = NSSize(width: 540, height: 360)
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(points.width) * 2, pixelsHigh: Int(points.height) * 2,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
rep.size = points
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

NSGradient(colors: [
    NSColor(srgbRed: 0.93, green: 0.93, blue: 0.91, alpha: 1),
    NSColor(srgbRed: 1.00, green: 0.80, blue: 0.56, alpha: 1),
    NSColor(srgbRed: 1.00, green: 0.72, blue: 0.40, alpha: 1),
])?.draw(in: NSRect(origin: .zero, size: points), angle: 90)

// Icons are centred 170 pt from the top (AppKit y is measured from the bottom), at x=135 and x=405.
let midY = points.height - 170
let ink = NSColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 0.55)
ink.setStroke()
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 220, y: midY))
arrow.line(to: NSPoint(x: 316, y: midY))
arrow.lineWidth = 6
arrow.lineCapStyle = .round
arrow.stroke()
let head = NSBezierPath()
head.move(to: NSPoint(x: 302, y: midY + 14))
head.line(to: NSPoint(x: 318, y: midY))
head.line(to: NSPoint(x: 302, y: midY - 14))
head.lineWidth = 6
head.lineCapStyle = .round
head.lineJoinStyle = .round
head.stroke()

let style = NSMutableParagraphStyle()
style.alignment = .center
NSAttributedString(string: "Drag HeyKiki to Applications", attributes: [
    .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
    .foregroundColor: ink,
    .paragraphStyle: style,
]).draw(in: NSRect(x: 0, y: 46, width: points.width, height: 20))

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
let out = CommandLine.arguments.dropFirst().first ?? "Resources/dmg-background.png"
try png.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
