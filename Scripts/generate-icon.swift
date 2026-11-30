#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// Generates a multi-resolution native macOS AppIcon.icns directly from CoreGraphics PNG frames.
let rootDir: URL = {
    let args = CommandLine.arguments
    if args.count > 1 {
        return URL(fileURLWithPath: args[1])
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}()

let outputIcns = rootDir.appendingPathComponent("Resources/AppIcon.icns")

func renderIcon(pixelSize: Int) -> Data? {
    let s = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // macOS standard icon inset (~8.5% margin around the squircle)
    let inset = s * 0.085
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let squirclePath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle drop shadow under the icon tile
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.035, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.32))
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(red: 0.07, green: 0.11, blue: 0.22, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle for gradient + inner graphics
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.06, green: 0.09, blue: 0.19, alpha: 1.0),
        CGColor(red: 0.09, green: 0.22, blue: 0.44, alpha: 1.0),
        CGColor(red: 0.07, green: 0.44, blue: 0.68, alpha: 1.0)
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: cardRect.minX, y: cardRect.minY),
            end: CGPoint(x: cardRect.maxX, y: cardRect.maxY),
            options: []
        )
    }

    // Soft radial ambient glow behind Wi-Fi arcs
    let glowCenter = CGPoint(x: s * 0.5, y: s * 0.56)
    let glowColors = [
        CGColor(red: 0.25, green: 0.85, blue: 0.98, alpha: 0.26),
        CGColor(red: 0.25, green: 0.85, blue: 0.98, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: glowCenter,
            startRadius: 0,
            endCenter: glowCenter,
            endRadius: cardRect.width * 0.52,
            options: []
        )
    }

    // Subtle telemetry pulse wave in lower third
    let waveY = cardRect.minY + cardRect.height * 0.18
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 0.30, green: 0.92, blue: 0.68, alpha: 0.55))
    ctx.setLineWidth(max(1.0, s * 0.018))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.beginPath()
    let x0 = cardRect.minX + cardRect.width * 0.12
    let x1 = cardRect.maxX - cardRect.width * 0.12
    let w = x1 - x0
    ctx.move(to: CGPoint(x: x0, y: waveY))
    ctx.addLine(to: CGPoint(x: x0 + w * 0.26, y: waveY))
    ctx.addLine(to: CGPoint(x: x0 + w * 0.34, y: waveY + cardRect.height * 0.065))
    ctx.addLine(to: CGPoint(x: x0 + w * 0.42, y: waveY - cardRect.height * 0.045))
    ctx.addLine(to: CGPoint(x: x0 + w * 0.50, y: waveY + cardRect.height * 0.085))
    ctx.addLine(to: CGPoint(x: x0 + w * 0.58, y: waveY - cardRect.height * 0.03))
    ctx.addLine(to: CGPoint(x: x0 + w * 0.66, y: waveY))
    ctx.addLine(to: CGPoint(x: x1, y: waveY))
    ctx.strokePath()
    ctx.restoreGState()

    // Crisp 3-arc Wi-Fi signal icon
    let wifiOrigin = CGPoint(x: s * 0.5, y: cardRect.minY + cardRect.height * 0.35)
    let strokeWidth = max(1.5, cardRect.width * 0.068)
    let startAngle = CGFloat.pi * 0.24
    let endAngle = CGFloat.pi * 0.76
    let radii: [(CGFloat, CGFloat)] = [
        (cardRect.width * 0.41, 0.96),
        (cardRect.width * 0.28, 0.98),
        (cardRect.width * 0.15, 1.0)
    ]

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.025, color: CGColor(red: 0.0, green: 0.12, blue: 0.25, alpha: 0.38))
    ctx.setLineCap(.round)
    ctx.setLineWidth(strokeWidth)

    for (radius, alpha) in radii {
        ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: alpha))
        ctx.beginPath()
        ctx.addArc(center: wifiOrigin, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        ctx.strokePath()
    }

    // Glowing mint center dot
    let dotRadius = cardRect.width * 0.056
    let dotRect = CGRect(x: wifiOrigin.x - dotRadius, y: wifiOrigin.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
    ctx.setFillColor(CGColor(red: 0.32, green: 0.96, blue: 0.72, alpha: 1.0))
    ctx.fillEllipse(in: dotRect)
    ctx.restoreGState()

    // Subtle glass rim highlight
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.22))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])
}

// Standard Apple ICNS PNG chunk types (16px through 1024px @1x/@2x)
let icnsChunks: [(ostype: String, pixels: Int)] = [
    ("icp4", 16),   // 16x16
    ("ic11", 32),   // 16x16@2x
    ("icp5", 32),   // 32x32
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024)  // 512x512@2x
]

var renderedCache: [Int: Data] = [:]
var body = Data()

for entry in icnsChunks {
    let pngData: Data
    if let cached = renderedCache[entry.pixels] {
        pngData = cached
    } else {
        guard let rendered = renderIcon(pixelSize: entry.pixels) else {
            fputs("Failed to render \(entry.pixels)px icon\n", stderr)
            exit(1)
        }
        renderedCache[entry.pixels] = rendered
        pngData = rendered
    }

    var chunkLen = UInt32(8 + pngData.count).bigEndian
    body.append(contentsOf: entry.ostype.utf8)
    withUnsafeBytes(of: &chunkLen) { body.append(contentsOf: $0) }
    body.append(pngData)
}

var icns = Data()
var totalLen = UInt32(8 + body.count).bigEndian
icns.append(contentsOf: "icns".utf8)
withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
icns.append(body)

try FileManager.default.createDirectory(at: outputIcns.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outputIcns, options: .atomic)
print("Generated \(outputIcns.path) (\(icns.count) bytes)")
