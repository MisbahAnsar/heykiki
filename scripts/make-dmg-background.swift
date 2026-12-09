#!/usr/bin/env swift
import AppKit

// HeyKiki DMG background: sunrise wash, arrow from the app icon to Applications. 540×360 @2x.
let size = NSSize(width: 1080, height: 720)
let img = NSImage(size: size)
img.lockFocus()
NSGradient(colors: [
    NSColor(srgbRed: 1, green: 0.72, blue: 0.40, alpha: 1),
    NSColor(srgbRed: 0.98, green: 0.50, blue: 0.28, alpha: 1),
    NSColor(srgbRed: 0.93, green: 0.93, blue: 0.91, alpha: 1),
])?.draw(in: NSRect(origin: .zero, size: size), angle: -90)

let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 380, y: 360))
arrow.curve(to: NSPoint(x: 700, y: 360), controlPoint1: NSPoint(x: 500, y: 430), controlPoint2: NSPoint(x: 580, y: 430))
NSColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 0.55).setStroke()
arrow.lineWidth = 8
arrow.lineCapStyle = .round
arrow.stroke()
let head = NSBezierPath()
head.move(to: NSPoint(x: 670, y: 390))
head.line(to: NSPoint(x: 720, y: 360))
head.line(to: NSPoint(x: 670, y: 330))
NSColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 0.55).setFill()
head.fill()

img.unlockFocus()
guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
let out = CommandLine.arguments.dropFirst().first ?? "Resources/dmg-background.png"
try png.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
