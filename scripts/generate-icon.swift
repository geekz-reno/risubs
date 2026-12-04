import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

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

func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func drawLinearGradient(
    in ctx: CGContext,
    rect: CGRect,
    colors: [(CGFloat, CGFloat, CGFloat, CGFloat)],
    start: CGPoint,
    end: CGPoint
) {
    let cs = CGColorSpaceCreateDeviceRGB()
    let cgColors = colors.map { CGColor(colorSpace: cs, components: [$0.0, $0.1, $0.2, $0.3])! } as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: cgColors, locations: nil) {
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
}

func drawRecurringGlyph(in ctx: CGContext, center: CGPoint, radius: CGFloat, lineWidth: CGFloat) {
    ctx.saveGState()
    ctx.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 0.98)
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Two opposing clockwise arcs (top-left -> right, bottom-right -> left) with clean rounded chevrons.
    let gap: CGFloat = 0.46
    let arcs: [(start: CGFloat, end: CGFloat)] = [
        (.pi - gap, gap),
        (2 * .pi - gap, .pi + gap)
    ]

    for arc in arcs {
        ctx.beginPath()
        ctx.addArc(center: center, radius: radius, startAngle: arc.start, endAngle: arc.end, clockwise: true)
        ctx.strokePath()

        // Smooth chevron arrowhead seated cleanly at arc.end, pointing clockwise (tangent = end - pi/2).
        let tip = CGPoint(
            x: center.x + cos(arc.end) * radius,
            y: center.y + sin(arc.end) * radius
        )
        let tangent = arc.end - .pi / 2
        let leg = lineWidth * 1.45
        let spread: CGFloat = 0.72

        let arm1 = CGPoint(
            x: tip.x - cos(tangent - spread) * leg,
            y: tip.y - sin(tangent - spread) * leg
        )
        let arm2 = CGPoint(
            x: tip.x - cos(tangent + spread) * leg,
            y: tip.y - sin(tangent + spread) * leg
        )

        ctx.beginPath()
        ctx.move(to: arm1)
        ctx.addLine(to: tip)
        ctx.addLine(to: arm2)
        ctx.strokePath()
    }
    ctx.restoreGState()
}

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // 1. Standard macOS HIG squircle geometry (~824/1024 inset, subtle elevation shadow).
    let inset = s * 0.0976
    let tileRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let tileRadius = tileRect.width * 0.225
    let tilePath = roundedRectPath(tileRect, radius: tileRadius)

    // Soft ambient shadow under the macOS app tile.
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.032,
        color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.36])
    )
    ctx.setFillColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
    ctx.addPath(tilePath)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Obsidian slate surface clipped inside tile.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    drawLinearGradient(
        in: ctx,
        rect: tileRect,
        colors: [
            (0.145, 0.160, 0.198, 1.0),
            (0.082, 0.092, 0.118, 1.0),
            (0.055, 0.062, 0.082, 1.0)
        ],
        start: CGPoint(x: tileRect.midX, y: tileRect.maxY),
        end: CGPoint(x: tileRect.midX, y: tileRect.minY)
    )

    // Subtle cool top radial bloom for physical glass/metal depth.
    let bloomColors = [
        CGColor(colorSpace: colorSpace, components: [0.30, 0.78, 0.65, 0.14])!,
        CGColor(colorSpace: colorSpace, components: [0.20, 0.40, 0.55, 0.04])!,
        CGColor(colorSpace: colorSpace, components: [0.0, 0.0, 0.0, 0.0])!
    ] as CFArray
    if let radial = CGGradient(colorsSpace: colorSpace, colors: bloomColors, locations: [0.0, 0.52, 1.0]) {
        let bloomCenter = CGPoint(x: tileRect.midX, y: tileRect.maxY - tileRect.height * 0.12)
        ctx.drawRadialGradient(
            radial,
            startCenter: bloomCenter,
            startRadius: 0,
            endCenter: bloomCenter,
            endRadius: tileRect.width * 0.72,
            options: [.drawsAfterEndLocation]
        )
    }

    // 3. Layered subscription card stack (3 precision cards, optically centered).
    let frontW = tileRect.width * 0.69
    let frontH = tileRect.height * 0.44
    let frontX = tileRect.midX - frontW / 2
    let frontY = tileRect.minY + tileRect.height * 0.228
    let frontRect = CGRect(x: frontX, y: frontY, width: frontW, height: frontH)
    let frontRadius = tileRect.width * 0.068

    // Back card 2 (topmost peek)
    let back2W = frontW * 0.74
    let back2H = frontH * 0.72
    let back2Rect = CGRect(
        x: tileRect.midX - back2W / 2,
        y: frontRect.maxY - back2H + tileRect.height * 0.145,
        width: back2W,
        height: back2H
    )
    let back2Path = roundedRectPath(back2Rect, radius: frontRadius * 0.85)
    ctx.saveGState()
    ctx.addPath(back2Path)
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        rect: back2Rect,
        colors: [
            (0.24, 0.28, 0.35, 0.85),
            (0.15, 0.18, 0.23, 0.90)
        ],
        start: CGPoint(x: back2Rect.midX, y: back2Rect.maxY),
        end: CGPoint(x: back2Rect.midX, y: back2Rect.minY)
    )
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 0.11)
    ctx.setLineWidth(max(0.75, s * 0.0025))
    ctx.addPath(back2Path)
    ctx.strokePath()
    ctx.restoreGState()

    // Back card 1 (middle peek, subtle emerald-tinted slate)
    let back1W = frontW * 0.87
    let back1H = frontH * 0.82
    let back1Rect = CGRect(
        x: tileRect.midX - back1W / 2,
        y: frontRect.maxY - back1H + tileRect.height * 0.078,
        width: back1W,
        height: back1H
    )
    let back1Path = roundedRectPath(back1Rect, radius: frontRadius * 0.92)
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.010),
        blur: s * 0.022,
        color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.32])
    )
    ctx.setFillColor(red: 0.20, green: 0.24, blue: 0.30, alpha: 1.0)
    ctx.addPath(back1Path)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(back1Path)
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        rect: back1Rect,
        colors: [
            (0.32, 0.37, 0.46, 1.0),
            (0.20, 0.24, 0.31, 1.0)
        ],
        start: CGPoint(x: back1Rect.midX, y: back1Rect.maxY),
        end: CGPoint(x: back1Rect.midX, y: back1Rect.minY)
    )
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 0.16)
    ctx.setLineWidth(max(0.75, s * 0.0025))
    ctx.addPath(back1Path)
    ctx.strokePath()
    ctx.restoreGState()

    // Front hero card (crisp bright silver-white with grounded shadow)
    let frontPath = roundedRectPath(frontRect, radius: frontRadius)
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.020),
        blur: s * 0.040,
        color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.45])
    )
    ctx.setFillColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1.0)
    ctx.addPath(frontPath)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(frontPath)
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        rect: frontRect,
        colors: [
            (1.00, 1.00, 1.00, 1.0),
            (0.94, 0.955, 0.975, 1.0),
            (0.88, 0.905, 0.940, 1.0)
        ],
        start: CGPoint(x: frontRect.midX, y: frontRect.maxY),
        end: CGPoint(x: frontRect.midX, y: frontRect.minY)
    )

    // Emerald circular recurring badge on left of front card.
    let badgeDiameter = frontRect.height * 0.56
    let badgeX = frontRect.minX + frontRect.width * 0.105
    let badgeY = frontRect.midY - badgeDiameter / 2
    let badgeRect = CGRect(x: badgeX, y: badgeY, width: badgeDiameter, height: badgeDiameter)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.008),
        blur: s * 0.018,
        color: CGColor(colorSpace: colorSpace, components: [0.04, 0.58, 0.46, 0.35])
    )
    ctx.setFillColor(red: 0.06, green: 0.72, blue: 0.52, alpha: 1.0)
    ctx.fillEllipse(in: badgeRect)
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addEllipse(in: badgeRect)
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        rect: badgeRect,
        colors: [
            (0.12, 0.82, 0.60, 1.0),
            (0.03, 0.58, 0.47, 1.0)
        ],
        start: CGPoint(x: badgeRect.midX, y: badgeRect.maxY),
        end: CGPoint(x: badgeRect.midX, y: badgeRect.minY)
    )
    ctx.restoreGState()

    drawRecurringGlyph(
        in: ctx,
        center: CGPoint(x: badgeRect.midX, y: badgeRect.midY),
        radius: badgeDiameter * 0.255,
        lineWidth: max(1.2, badgeDiameter * 0.088)
    )

    // Minimalist typographic bars on right of front card (reads cleanly even at 32px).
    let barX = badgeRect.maxX + frontRect.width * 0.085
    let maxBarW = frontRect.maxX - barX - frontRect.width * 0.11

    let primaryBarH = frontRect.height * 0.135
    let primaryBarRect = CGRect(
        x: barX,
        y: frontRect.midY + frontRect.height * 0.045,
        width: maxBarW,
        height: primaryBarH
    )
    ctx.setFillColor(red: 0.12, green: 0.145, blue: 0.195, alpha: 0.92)
    ctx.addPath(roundedRectPath(primaryBarRect, radius: primaryBarH / 2))
    ctx.fillPath()

    let secondaryBarH = frontRect.height * 0.105
    let secondaryBarRect = CGRect(
        x: barX,
        y: frontRect.midY - frontRect.height * 0.045 - secondaryBarH,
        width: maxBarW * 0.62,
        height: secondaryBarH
    )
    ctx.setFillColor(red: 0.50, green: 0.56, blue: 0.65, alpha: 0.72)
    ctx.addPath(roundedRectPath(secondaryBarRect, radius: secondaryBarH / 2))
    ctx.fillPath()

    ctx.restoreGState() // End front card clip

    // Specular inner rim along the obsidian squircle edge.
    let rimInset = max(0.75, s * 0.0028)
    let rimRect = tileRect.insetBy(dx: rimInset, dy: rimInset)
    let rimPath = roundedRectPath(rimRect, radius: tileRadius - rimInset)
    ctx.saveGState()
    ctx.addPath(rimPath)
    ctx.setLineWidth(max(1.0, s * 0.0045))
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    drawLinearGradient(
        in: ctx,
        rect: tileRect,
        colors: [
            (1.0, 1.0, 1.0, 0.22),
            (1.0, 1.0, 1.0, 0.06),
            (1.0, 1.0, 1.0, 0.02)
        ],
        start: CGPoint(x: tileRect.midX, y: tileRect.maxY),
        end: CGPoint(x: tileRect.midX, y: tileRect.minY)
    )
    ctx.restoreGState()

    ctx.restoreGState() // End tile clip

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

for (filename, px) in specs {
    let png = renderIcon(size: px)
    try png.write(to: outputDir.appendingPathComponent(filename))
}
