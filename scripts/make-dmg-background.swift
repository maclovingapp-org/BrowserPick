#!/usr/bin/env swift
// Renders the DMG window background (660×460 pt, @2x) — swift scripts/make-dmg-background.swift <out.png>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "dmg-background.png"
let width = 660.0, height = 460.0, scale = 2.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let blue = NSColor(srgbRed: 0.16, green: 0.36, blue: 0.98, alpha: 1)
let violet = NSColor(srgbRed: 0.49, green: 0.29, blue: 0.95, alpha: 1)
NSGradient(colors: [NSColor(white: 0.985, alpha: 1), NSColor(srgbRed: 0.94, green: 0.93, blue: 1, alpha: 1)])!
    .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)
for (center, color, radius) in [(NSPoint(x: 90, y: 360), blue, 170.0), (NSPoint(x: 590, y: 60), violet, 190.0)] {
    NSGradient(colors: [color.withAlphaComponent(0.16), color.withAlphaComponent(0)])!
        .draw(fromCenter: center, radius: 0, toCenter: center, radius: radius, options: [])
}
// Arrow from the app icon slot (x 170) to Applications (x 490), icons centred at y = 170 (from top).
let arrowY = height - 170
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 250, y: arrowY))
arrow.line(to: NSPoint(x: 400, y: arrowY))
arrow.lineWidth = 6
arrow.lineCapStyle = .round
NSGradient(starting: blue, ending: violet)!.draw(in: arrow.bounds.insetBy(dx: -4, dy: -4), angle: 0)
blue.withAlphaComponent(0.85).setStroke()
arrow.stroke()
let head = NSBezierPath()
head.move(to: NSPoint(x: 414, y: arrowY))
head.line(to: NSPoint(x: 394, y: arrowY + 14))
head.line(to: NSPoint(x: 394, y: arrowY - 14))
head.close()
violet.setFill()
head.fill()
let style = NSMutableParagraphStyle()
style.alignment = .center
func text(_ string: String, _ y: Double, _ size: Double, _ weight: NSFont.Weight, _ color: NSColor) {
    (string as NSString).draw(in: NSRect(x: 0, y: y, width: width, height: size + 8), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style
    ])
}
text("Drag BrowserPick to Applications", height - 60, 20, .semibold, NSColor(white: 0.15, alpha: 1))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: out))
print("wrote \(out)")
