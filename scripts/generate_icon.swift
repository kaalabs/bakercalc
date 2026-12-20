#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputIcnsPath = CommandLine.arguments[1]

func renderIconPNG(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    rep.size = NSSize(width: pixelSize, height: pixelSize)
    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    let s = CGFloat(pixelSize)
    let rect = CGRect(x: 0, y: 0, width: s, height: s)

    // macOS rounded squircle background
    let inset = s * 0.08
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Warm bakery gradient (golden crust to rich terracotta amber)
    let colors = [
        NSColor(calibratedRed: 0.94, green: 0.72, blue: 0.36, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.74, green: 0.39, blue: 0.11, alpha: 1.0).cgColor
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
            end: CGPoint(x: cardRect.midX, y: cardRect.minY),
            options: []
        )
        ctx.restoreGState()
    }

    // Subtle inner highlight border
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()
    ctx.restoreGState()

    // Stylized artisan boule (sourdough dome) in warm cream
    ctx.saveGState()
    let loafWidth = cardRect.width * 0.66
    let loafHeight = cardRect.height * 0.38
    let loafX = cardRect.midX - loafWidth / 2
    let loafY = cardRect.minY + cardRect.height * 0.22

    let loafPath = CGMutablePath()
    loafPath.move(to: CGPoint(x: loafX + loafWidth * 0.08, y: loafY))
    loafPath.addLine(to: CGPoint(x: loafX + loafWidth * 0.92, y: loafY))
    loafPath.addQuadCurve(
        to: CGPoint(x: loafX + loafWidth, y: loafY + loafHeight * 0.28),
        control: CGPoint(x: loafX + loafWidth, y: loafY)
    )
    loafPath.addCurve(
        to: CGPoint(x: loafX, y: loafY + loafHeight * 0.28),
        control1: CGPoint(x: loafX + loafWidth * 0.94, y: loafY + loafHeight * 1.15),
        control2: CGPoint(x: loafX + loafWidth * 0.06, y: loafY + loafHeight * 1.15)
    )
    loafPath.addQuadCurve(
        to: CGPoint(x: loafX + loafWidth * 0.08, y: loafY),
        control: CGPoint(x: loafX, y: loafY)
    )
    loafPath.closeSubpath()

    ctx.setFillColor(NSColor(calibratedRed: 0.99, green: 0.96, blue: 0.90, alpha: 0.96).cgColor)
    ctx.addPath(loafPath)
    ctx.fillPath()

    // Three artisan baker's scoring slashes across the boule
    ctx.setStrokeColor(NSColor(calibratedRed: 0.72, green: 0.37, blue: 0.10, alpha: 0.95).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.030))
    ctx.setLineCap(.round)
    for offset in [-0.18, 0.0, 0.18] {
        let cx = cardRect.midX + loafWidth * offset
        let cy = loafY + loafHeight * 0.54
        let dx = loafWidth * 0.075
        let dy = loafHeight * 0.24
        ctx.move(to: CGPoint(x: cx - dx, y: cy - dy))
        ctx.addLine(to: CGPoint(x: cx + dx, y: cy + dy))
        ctx.strokePath()
    }
    ctx.restoreGState()

    // Crisp "100%" baker's math badge above the loaf
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: s * 0.21, weight: .heavy),
        .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.98, blue: 0.93, alpha: 0.95)
    ]
    let badgeText = NSAttributedString(string: "100%", attributes: attrs)
    let textSize = badgeText.size()
    let textOrigin = CGPoint(
        x: cardRect.midX - textSize.width / 2,
        y: cardRect.maxY - cardRect.height * 0.33
    )
    badgeText.draw(at: textOrigin)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

// Standard macOS PNG-based ICNS entries
let entries: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("icp6", 64),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

var body = Data()
for (fourCC, px) in entries {
    guard let png = renderIconPNG(pixelSize: px) else { continue }
    body.append(contentsOf: fourCC.utf8)
    appendUInt32BE(UInt32(8 + png.count), to: &body)
    body.append(png)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

let outURL = URL(fileURLWithPath: outputIcnsPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outURL, options: .atomic)
print("Generated \(outputIcnsPath) (\(icns.count) bytes)")
