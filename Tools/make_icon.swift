#!/usr/bin/env swift
// Render the Vox app icon at every required size.
// Run: swift Tools/make_icon.swift

import AppKit
import Foundation

let outDir = "/Users/shaharsolomons/Documents/Code/Vox/Vox/Assets.xcassets/AppIcon.appiconset"
let sizes = [16, 32, 64, 128, 256, 512, 1024]

func renderIconPNG(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 32
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    defer { NSGraphicsContext.restoreGraphicsState() }

    // Clear transparent canvas
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: s, height: s).fill()

    // Squircle clip (continuous-looking corner)
    let corner = s * 0.225
    let squircle = NSBezierPath(
        roundedRect: NSRect(x: 0, y: 0, width: s, height: s),
        xRadius: corner, yRadius: corner
    )

    NSGraphicsContext.current!.saveGraphicsState()
    squircle.addClip()

    // Cream gradient background (lighter top-left → slightly darker bottom-right)
    let cream     = NSColor(srgbRed: 0xF4/255.0, green: 0xEF/255.0, blue: 0xE2/255.0, alpha: 1)
    let creamDark = NSColor(srgbRed: 0xE6/255.0, green: 0xDD/255.0, blue: 0xC4/255.0, alpha: 1)
    if let bg = NSGradient(colors: [cream, creamDark]) {
        bg.draw(in: NSRect(x: 0, y: 0, width: s, height: s), angle: -45)
    }

    // Soft yellow glow top-left
    let yellowSoft = NSColor(srgbRed: 0xFF/255.0, green: 0xF1/255.0, blue: 0xC2/255.0, alpha: 0.85)
    if let glow = NSGradient(colors: [yellowSoft, NSColor.clear]) {
        glow.draw(
            in: NSRect(x: -s * 0.2, y: s * 0.4, width: s * 1.0, height: s * 1.0),
            relativeCenterPosition: NSPoint(x: -0.3, y: 0.3)
        )
    }

    // ---- The mark: 5 waveform bars (M-shape peak in the middle) ----
    let yellow = NSColor(srgbRed: 0xF4/255.0, green: 0xB8/255.0, blue: 0x2A/255.0, alpha: 1)
    let yellowWarm = NSColor(srgbRed: 0xF2/255.0, green: 0xA5/255.0, blue: 0x16/255.0, alpha: 1)
    let ink    = NSColor(srgbRed: 0x0A/255.0, green: 0x0A/255.0, blue: 0x0A/255.0, alpha: 1)

    let barCount = 5
    let groupW = s * 0.58
    let barW = groupW * 0.12
    let gap = (groupW - CGFloat(barCount) * barW) / CGFloat(barCount - 1)
    let startX = (s - groupW) / 2
    let centerY = s * 0.50

    // Peak shape: low, medium, tall, medium, low
    let heightFractions: [CGFloat] = [0.26, 0.44, 0.62, 0.44, 0.26]

    // Subtle shadow under all bars first
    NSGraphicsContext.current!.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.10)
    shadow.shadowBlurRadius = max(2, s * 0.012)
    shadow.shadowOffset = NSSize(width: 0, height: -max(1, s * 0.006))
    shadow.set()

    for i in 0..<barCount {
        let h = heightFractions[i] * s
        let x = startX + CGFloat(i) * (barW + gap)
        let y = centerY - h / 2
        let rect = NSRect(x: x, y: y, width: barW, height: h)
        let cornerR = barW * 0.42
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerR, yRadius: cornerR)

        if i == 2 {
            // Center bar — yellow vertical gradient
            NSGraphicsContext.current!.saveGraphicsState()
            path.addClip()
            if let g = NSGradient(colors: [yellow, yellowWarm]) {
                g.draw(in: rect, angle: -90)
            }
            NSGraphicsContext.current!.restoreGraphicsState()
            // Subtle outline
            yellowWarm.withAlphaComponent(0.35).setStroke()
            path.lineWidth = max(0.5, s * 0.002)
            path.stroke()
        } else {
            ink.setFill()
            path.fill()
        }
    }
    NSGraphicsContext.current!.restoreGraphicsState() // remove shadow

    NSGraphicsContext.current!.restoreGraphicsState() // remove squircle clip

    // Hairline outer border for definition at small sizes
    NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.06).setStroke()
    let edge = NSBezierPath(
        roundedRect: NSRect(x: 0.5, y: 0.5, width: s - 1, height: s - 1),
        xRadius: corner, yRadius: corner
    )
    edge.lineWidth = 1
    edge.stroke()

    return rep.representation(using: .png, properties: [:])
}

for size in sizes {
    guard let data = renderIconPNG(size: size) else {
        FileHandle.standardError.write("Failed to render \(size)\n".data(using: .utf8)!)
        exit(1)
    }
    let url = URL(fileURLWithPath: "\(outDir)/icon_\(size).png")
    try! data.write(to: url)
    print("Wrote \(url.lastPathComponent) (\(data.count) bytes)")
}
