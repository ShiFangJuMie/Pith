#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let s = CGFloat(pixelSize)
    guard let colorSpace = CGColorSpace(name: CGColorSpace.displayP3),
          let ctx = CGContext(
              data: nil,
              width: pixelSize,
              height: pixelSize,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        return nil
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS standard squircle padding (~9.7% inset on 1024 canvas)
    let inset = s * 0.095
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Deep slate-emerald studio surface gradient
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let bgColors = [
        CGColor(colorSpace: colorSpace, components: [0.08, 0.13, 0.16, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.05, 0.08, 0.10, 1.0])!
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    // Subtle inner highlight border
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.14])!)
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    // Geometric "Pith" lossless compression motif: two precision-converging chevrons + crisp core diamond
    let cx = s * 0.5
    let cy = s * 0.5
    let coreR = s * 0.135

    let emerald = CGColor(colorSpace: colorSpace, components: [0.18, 0.86, 0.58, 1.0])!
    let crispWhite = CGColor(colorSpace: colorSpace, components: [0.96, 0.98, 0.99, 1.0])!

    // Center diamond ("the pith" — intact lossless core)
    let diamond = CGMutablePath()
    diamond.move(to: CGPoint(x: cx, y: cy + coreR))
    diamond.addLine(to: CGPoint(x: cx + coreR, y: cy))
    diamond.addLine(to: CGPoint(x: cx, y: cy - coreR))
    diamond.addLine(to: CGPoint(x: cx - coreR, y: cy))
    diamond.closeSubpath()
    ctx.addPath(diamond)
    ctx.setFillColor(emerald)
    ctx.fillPath()

    // Top & bottom inward compression brackets
    ctx.setStrokeColor(crispWhite)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(max(1.5, s * 0.055))

    let span = s * 0.155
    let tipGap = s * 0.195

    let brackets = CGMutablePath()
    // Top chevron pointing inward
    brackets.move(to: CGPoint(x: cx - span, y: cy + tipGap + span * 0.62))
    brackets.addLine(to: CGPoint(x: cx, y: cy + tipGap))
    brackets.addLine(to: CGPoint(x: cx + span, y: cy + tipGap + span * 0.62))

    // Bottom chevron pointing inward
    brackets.move(to: CGPoint(x: cx - span, y: cy - tipGap - span * 0.62))
    brackets.addLine(to: CGPoint(x: cx, y: cy - tipGap))
    brackets.addLine(to: CGPoint(x: cx + span, y: cy - tipGap - span * 0.62))

    ctx.addPath(brackets)
    ctx.strokePath()
    ctx.restoreGState()

    guard let cgImg = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImg)
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    guard let pngData = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try pngData.write(to: iconsetURL.appendingPathComponent(filename))
}
