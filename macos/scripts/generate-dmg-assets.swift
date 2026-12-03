#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate-dmg-assets.swift <version> <output-dir>\n", stderr)
    exit(1)
}

let version = CommandLine.arguments[1]
let outDir = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let fm = FileManager.default
try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

// MARK: - Color & Drawing Helpers

private func cg(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a).cgColor
}

private func ns(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> NSColor {
    NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

private func fillLinearGradient(
    _ ctx: CGContext,
    path: CGPath,
    stops: [(CGFloat, CGColor)],
    start: CGPoint,
    end: CGPoint
) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let colors = stops.map(\.1) as CFArray
    let locs = stops.map(\.0)
    guard let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locs) else { return }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(
        grad,
        start: start,
        end: end,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    ctx.restoreGState()
}

private func renderPNG(
    to url: URL,
    width: CGFloat,
    height: CGFloat,
    scale: CGFloat,
    draw: (CGContext, CGSize) -> Void
) throws {
    let pxW = Int(width * scale)
    let pxH = Int(height * scale)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("Failed to allocate NSBitmapImageRep for \(url.path)")
    }
    rep.size = NSSize(width: width, height: height)

    guard let baseCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("Failed to create NSGraphicsContext for \(url.path)")
    }
    let ctx = baseCtx.cgContext
    ctx.translateBy(x: 0, y: height)
    ctx.scaleBy(x: 1, y: -1)
    let flippedCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = flippedCtx
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    draw(ctx, CGSize(width: width, height: height))

    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG for \(url.path)")
    }
    try data.write(to: url)
}

private func drawText(
    _ text: String,
    at point: CGPoint,
    font: NSFont,
    color: NSColor,
    alignment: NSTextAlignment = .left,
    maxWidth: CGFloat = 600
) {
    let para = NSMutableParagraphStyle()
    para.alignment = alignment
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: para
    ]
    let attr = NSAttributedString(string: text, attributes: attrs)
    let measured = attr.boundingRect(
        with: NSSize(width: maxWidth, height: 120),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    )
    let drawX: CGFloat
    switch alignment {
    case .center:
        drawX = point.x - maxWidth / 2.0
    case .right:
        drawX = point.x - maxWidth
    default:
        drawX = point.x
    }
    attr.draw(in: NSRect(x: drawX, y: point.y, width: maxWidth, height: ceil(measured.height) + 4))
}

// MARK: - Option C Background (660 x 420 pt) + Invisible Modern -> Pixel Threshold

private func drawOptionCBackground(ctx: CGContext, bounds: CGRect, version: String) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let thresholdX: CGFloat = bounds.midX // 330pt: invisible Modern -> Pixel boundary

    // Lower silver-porcelain stage (seamless across left & right, natural high contrast for Finder's black labels)
    let stagePath = CGPath(rect: bounds, transform: nil)
    fillLinearGradient(
        ctx,
        path: stagePath,
        stops: [(0, cg(243, 246, 250)), (1, cg(228, 234, 243))],
        start: CGPoint(x: bounds.midX, y: 12),
        end: CGPoint(x: bounds.midX, y: bounds.height)
    )

    // Subtle cool-white sheen under the notch
    if let glow = CGGradient(
        colorsSpace: cs,
        colors: [cg(255, 255, 255, 0.55), cg(243, 246, 250, 0)] as CFArray,
        locations: [0, 1]
    ) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: bounds.midX, y: 46),
            startRadius: 0,
            endCenter: CGPoint(x: bounds.midX, y: 46),
            endRadius: 240,
            options: []
        )
    }

    // Invisible threshold -> Right half (x >= 330) subtly reveals 8-bit pixel dot-matrix
    ctx.saveGState()
    ctx.setShouldAntialias(false)
    let step: CGFloat = 8
    var py: CGFloat = 56
    while py < bounds.height - 68 {
        var px: CGFloat = thresholdX - 8
        while px < bounds.width - 16 {
            let t = max(0.0, min(1.0, (px - (thresholdX - 8)) / 36.0))
            let idx = Int(px / step) + Int(py / step)
            if (idx % 3 == 0 && Int(py / step) % 2 == 0) || (t < 0.7 && (idx * 7) % 5 == 0) {
                let alpha = 0.055 * t
                ctx.setFillColor(cg(15, 23, 42, alpha))
                ctx.fill(CGRect(x: px, y: py, width: 2, height: 2))
            }
            px += step
        }
        py += step
    }
    ctx.restoreGState()

    // Slim top matte-black MacBook bezel + seamless dipping notch
    let verFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    let verWidth = ceil((version as NSString).size(withAttributes: [.font: verFont]).width)
    let canopyH: CGFloat = 12
    let notchW: CGFloat = max(212, ceil(148 + verWidth))
    let notchDip: CGFloat = 46
    let notchLeft = bounds.midX - notchW / 2
    let notchRight = bounds.midX + notchW / 2
    let fillet: CGFloat = 10
    let cornerR: CGFloat = 14

    let bezel = CGMutablePath()
    bezel.move(to: CGPoint(x: 0, y: 0))
    bezel.addLine(to: CGPoint(x: bounds.width, y: 0))
    bezel.addLine(to: CGPoint(x: bounds.width, y: canopyH))
    bezel.addLine(to: CGPoint(x: notchRight + fillet, y: canopyH))
    bezel.addQuadCurve(to: CGPoint(x: notchRight, y: canopyH + fillet), control: CGPoint(x: notchRight, y: canopyH))
    bezel.addLine(to: CGPoint(x: notchRight, y: notchDip - cornerR))
    bezel.addArc(
        tangent1End: CGPoint(x: notchRight, y: notchDip),
        tangent2End: CGPoint(x: notchRight - cornerR, y: notchDip),
        radius: cornerR
    )
    bezel.addLine(to: CGPoint(x: notchLeft + cornerR, y: notchDip))
    bezel.addArc(
        tangent1End: CGPoint(x: notchLeft, y: notchDip),
        tangent2End: CGPoint(x: notchLeft, y: notchDip - cornerR),
        radius: cornerR
    )
    bezel.addLine(to: CGPoint(x: notchLeft, y: canopyH + fillet))
    bezel.addQuadCurve(to: CGPoint(x: notchLeft - fillet, y: canopyH), control: CGPoint(x: notchLeft, y: canopyH))
    bezel.addLine(to: CGPoint(x: 0, y: canopyH))
    bezel.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: cg(15, 23, 42, 0.22))
    ctx.addPath(bezel)
    ctx.setFillColor(cg(6, 8, 14))
    ctx.fillPath()
    ctx.restoreGState()

    // Hairline bezel rim
    let seam = CGMutablePath()
    seam.move(to: CGPoint(x: 0, y: canopyH))
    seam.addLine(to: CGPoint(x: notchLeft - fillet, y: canopyH))
    seam.addQuadCurve(to: CGPoint(x: notchLeft, y: canopyH + fillet), control: CGPoint(x: notchLeft, y: canopyH))
    seam.addLine(to: CGPoint(x: notchLeft, y: notchDip - cornerR))
    seam.addArc(
        tangent1End: CGPoint(x: notchLeft, y: notchDip),
        tangent2End: CGPoint(x: notchLeft + cornerR, y: notchDip),
        radius: cornerR
    )
    seam.addLine(to: CGPoint(x: notchRight - cornerR, y: notchDip))
    seam.addArc(
        tangent1End: CGPoint(x: notchRight, y: notchDip),
        tangent2End: CGPoint(x: notchRight, y: notchDip - cornerR),
        radius: cornerR
    )
    seam.addLine(to: CGPoint(x: notchRight, y: canopyH + fillet))
    seam.addQuadCurve(to: CGPoint(x: notchRight + fillet, y: canopyH), control: CGPoint(x: notchRight, y: canopyH))
    seam.addLine(to: CGPoint(x: bounds.width, y: canopyH))
    ctx.addPath(seam)
    ctx.setStrokeColor(cg(255, 255, 255, 0.14))
    ctx.setLineWidth(1.0)
    ctx.strokePath()

    // Notch content: glowing cyan dot + "Morrow" + version
    let notchMidY: CGFloat = 25
    ctx.setFillColor(cg(125, 211, 252, 0.30))
    ctx.fillEllipse(in: CGRect(x: notchLeft + 22, y: notchMidY - 6, width: 12, height: 12))
    ctx.setFillColor(cg(165, 236, 255))
    ctx.fillEllipse(in: CGRect(x: notchLeft + 25, y: notchMidY - 3, width: 6, height: 6))

    drawText(
        "Morrow",
        at: CGPoint(x: notchLeft + 42, y: notchMidY - 9),
        font: .systemFont(ofSize: 13.5, weight: .semibold),
        color: ns(248, 250, 252)
    )
    drawText(
        version,
        at: CGPoint(x: notchRight - 22, y: notchMidY - 7.5),
        font: verFont,
        color: ns(125, 211, 252, 0.88),
        alignment: .right,
        maxWidth: notchW - 80
    )

    // Pixel-stepped drop target well & registration brackets around Applications (centered at 474, 200)
    let rightCenter = CGPoint(x: 474, y: 200)
    let dz = CGRect(x: rightCenter.x - 62, y: rightCenter.y - 62, width: 124, height: 124)
    ctx.saveGState()
    ctx.setShouldAntialias(false)
    ctx.setFillColor(cg(255, 255, 255, 0.60))
    ctx.fill(dz)
    ctx.setStrokeColor(cg(148, 163, 184, 0.40))
    ctx.setLineWidth(1.0)
    ctx.stroke(dz)

    // Crisp 90-degree 2.5pt-thick pixel corner brackets
    let bRect = dz.insetBy(dx: -5, dy: -5)
    let leg: CGFloat = 14
    let t: CGFloat = 2.5
    ctx.setFillColor(cg(13, 91, 217, 0.72))
    // Top-left
    ctx.fill(CGRect(x: bRect.minX, y: bRect.minY, width: leg, height: t))
    ctx.fill(CGRect(x: bRect.minX, y: bRect.minY, width: t, height: leg))
    // Top-right
    ctx.fill(CGRect(x: bRect.maxX - leg, y: bRect.minY, width: leg, height: t))
    ctx.fill(CGRect(x: bRect.maxX - t, y: bRect.minY, width: t, height: leg))
    // Bottom-right
    ctx.fill(CGRect(x: bRect.maxX - leg, y: bRect.maxY - t, width: leg, height: t))
    ctx.fill(CGRect(x: bRect.maxX - t, y: bRect.maxY - leg, width: t, height: leg))
    // Bottom-left
    ctx.fill(CGRect(x: bRect.minX, y: bRect.maxY - t, width: leg, height: t))
    ctx.fill(CGRect(x: bRect.minX, y: bRect.maxY - leg, width: t, height: leg))
    ctx.restoreGState()

    // Modern -> Pixel Morphing Timeline Arrow at y = 200 (crosses invisible threshold at x = 330)
    let guideY: CGFloat = 200
    // Left half (x < 330): smooth Modern circles + anti-aliased vector track
    let dotXs: [CGFloat] = [272, 286, 300]
    let dotAlphas: [CGFloat] = [0.22, 0.45, 0.68]
    for (dx, alpha) in zip(dotXs, dotAlphas) {
        ctx.setFillColor(cg(13, 91, 217, alpha))
        ctx.fillEllipse(in: CGRect(x: dx - 2.2, y: guideY - 2.2, width: 4.4, height: 4.4))
    }
    let smoothTrack = CGPath(
        rect: CGRect(x: 310, y: guideY - 1.2, width: thresholdX - 310, height: 2.4),
        transform: nil
    )
    fillLinearGradient(
        ctx,
        path: smoothTrack,
        stops: [(0, cg(100, 116, 139, 0.30)), (1, cg(13, 91, 217, 0.85))],
        start: CGPoint(x: 310, y: guideY),
        end: CGPoint(x: thresholdX, y: guideY)
    )

    // Right half (x >= 330): morphs into crisp non-antialiased 8-bit pixel blocks + pixel chevron
    ctx.saveGState()
    ctx.setShouldAntialias(false)
    let pxUnit: CGFloat = 4.0
    // Subtle indigo-cyan pixel sparks right at the invisible crossover (x = 328..338)
    ctx.setFillColor(cg(108, 123, 255, 0.70))
    ctx.fill(CGRect(x: thresholdX - 2, y: guideY - 10, width: 3, height: 3))
    ctx.fill(CGRect(x: thresholdX + 4, y: guideY + 7, width: 3, height: 3))
    ctx.setFillColor(cg(14, 165, 233, 0.60))
    ctx.fill(CGRect(x: thresholdX + 8, y: guideY - 14, width: 2, height: 2))

    // Pixelated trail blocks from x = 330 to x = 382
    let pixelBlocks: [(CGFloat, CGFloat)] = [
        (332, guideY - 2),
        (338, guideY - 2),
        (344, guideY - 2),
        (352, guideY - 2),
        (360, guideY - 2),
        (368, guideY - 2),
        (376, guideY - 2)
    ]
    for (idx, (bx, by)) in pixelBlocks.enumerated() {
        let alpha = 0.78 + Double(idx) * 0.035
        ctx.setFillColor(cg(13, 91, 217, min(1.0, alpha)))
        ctx.fill(CGRect(x: bx, y: by, width: pxUnit, height: pxUnit))
    }

    // Crisp 8-bit pixel-art chevron >
    let chevBlocks: [(CGFloat, CGFloat)] = [
        (376, guideY - 10),
        (380, guideY - 6),
        (384, guideY - 2),
        (380, guideY + 2),
        (376, guideY + 6)
    ]
    ctx.setFillColor(cg(29, 78, 216))
    for (cx, cy) in chevBlocks {
        ctx.fill(CGRect(x: cx, y: cy, width: pxUnit, height: pxUnit))
    }
    ctx.restoreGState()

    // Bottom two-line installer instruction (high contrast on light porcelain stage)
    drawText(
        "Drag Morrow into Applications",
        at: CGPoint(x: bounds.midX, y: 352),
        font: .systemFont(ofSize: 13.5, weight: .semibold),
        color: ns(15, 23, 42),
        alignment: .center,
        maxWidth: 460
    )
    drawText(
        "Launch Morrow from Applications or Spotlight after copying",
        at: CGPoint(x: bounds.midX, y: 374),
        font: .systemFont(ofSize: 11.5, weight: .regular),
        color: ns(71, 85, 105),
        alignment: .center,
        maxWidth: 500
    )
}

// MARK: - Modern Tomo App Icon Fallback & DMG Volume Icon

private func drawModernTomoIcon(in rect: CGRect, ctx: CGContext) {
    let s = min(rect.width, rect.height) / 256.0
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY)
    ctx.scaleBy(x: s, y: s)

    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let sq = CGPath(roundedRect: CGRect(x: 25, y: 25, width: 206, height: 206), cornerWidth: 46.25, cornerHeight: 46.25, transform: nil)
    fillLinearGradient(ctx, path: sq, stops: [(0, cg(13, 17, 30)), (1, cg(26, 34, 58))], start: CGPoint(x: 128, y: 25), end: CGPoint(x: 128, y: 231))

    ctx.saveGState()
    ctx.addPath(sq)
    ctx.clip()

    if let haloGrad = CGGradient(
        colorsSpace: cs,
        colors: [cg(125, 211, 252, 0.26), cg(108, 123, 255, 0.12), cg(13, 17, 30, 0)] as CFArray,
        locations: [0, 0.55, 1]
    ) {
        ctx.drawRadialGradient(haloGrad, startCenter: CGPoint(x: 128, y: 128), startRadius: 0, endCenter: CGPoint(x: 128, y: 128), endRadius: 96, options: [])
    }

    ctx.setFillColor(cg(108, 123, 255))
    for nubX in [47.5, 198.0] as [CGFloat] {
        ctx.addPath(CGPath(roundedRect: CGRect(x: nubX, y: 111.5, width: 10.5, height: 28), cornerWidth: 5.25, cornerHeight: 5.25, transform: nil))
        ctx.fillPath()
    }

    let shell = CGPath(roundedRect: CGRect(x: 54.5, y: 61, width: 147, height: 134), cornerWidth: 37, cornerHeight: 37, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 10, color: cg(3, 5, 12, 0.72))
    ctx.addPath(shell)
    ctx.setFillColor(cg(241, 245, 249))
    ctx.fillPath()
    ctx.restoreGState()

    fillLinearGradient(
        ctx,
        path: shell,
        stops: [(0, cg(241, 245, 249)), (0.65, cg(203, 213, 225)), (1, cg(148, 163, 248))],
        start: CGPoint(x: 128, y: 61),
        end: CGPoint(x: 128, y: 195)
    )

    ctx.setFillColor(cg(255, 226, 154, 0.30))
    ctx.fillEllipse(in: CGRect(x: 128 - 6.5, y: 74.5 - 6.5, width: 13, height: 13))
    ctx.setFillColor(cg(255, 226, 154))
    ctx.fillEllipse(in: CGRect(x: 128 - 4.0, y: 74.5 - 4.0, width: 8, height: 8))

    let screen = CGPath(roundedRect: CGRect(x: 70.5, y: 85.5, width: 115, height: 79), cornerWidth: 24, cornerHeight: 24, transform: nil)
    fillLinearGradient(ctx, path: screen, stops: [(0, cg(8, 11, 20)), (1, cg(18, 24, 44))], start: CGPoint(x: 128, y: 85.5), end: CGPoint(x: 128, y: 164.5))
    ctx.addPath(screen)
    ctx.setStrokeColor(cg(125, 211, 252, 0.42))
    ctx.setLineWidth(1.0)
    ctx.strokePath()

    let face = CGMutablePath()
    face.move(to: CGPoint(x: 93.5, y: 121.5))
    face.addQuadCurve(to: CGPoint(x: 111.0, y: 121.5), control: CGPoint(x: 102.25, y: 108.0))
    face.move(to: CGPoint(x: 145.0, y: 121.5))
    face.addQuadCurve(to: CGPoint(x: 162.5, y: 121.5), control: CGPoint(x: 153.75, y: 108.0))
    face.move(to: CGPoint(x: 113.5, y: 138.0))
    face.addQuadCurve(to: CGPoint(x: 142.5, y: 138.0), control: CGPoint(x: 128.0, y: 151.0))

    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(face)
    ctx.setStrokeColor(cg(125, 211, 252, 0.28))
    ctx.setLineWidth(8.5)
    ctx.strokePath()

    ctx.addPath(face)
    ctx.setStrokeColor(cg(165, 236, 255))
    ctx.setLineWidth(5.2)
    ctx.strokePath()

    ctx.setFillColor(cg(108, 123, 255, 0.55))
    for cx in [117.0, 128.0, 139.0] as [CGFloat] {
        ctx.fillEllipse(in: CGRect(x: cx - 2.5, y: 178 - 2.5, width: 5, height: 5))
    }

    ctx.restoreGState()

    let rim = CGPath(roundedRect: CGRect(x: 25.5, y: 25.5, width: 205, height: 205), cornerWidth: 45.75, cornerHeight: 45.75, transform: nil)
    ctx.addPath(rim)
    ctx.setLineWidth(1.0)
    ctx.replacePathWithStrokedPath()
    if let stroked = ctx.path {
        fillLinearGradient(
            ctx,
            path: stroked,
            stops: [(0, cg(255, 255, 255, 0.24)), (0.4, cg(125, 211, 252, 0.10)), (1, cg(255, 255, 255, 0.04))],
            start: CGPoint(x: 128, y: 25),
            end: CGPoint(x: 128, y: 231)
        )
    }
    ctx.restoreGState()
}

private func drawModernVolumeIcon(in rect: CGRect, ctx: CGContext) {
    let s = min(rect.width, rect.height) / 256.0
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY)
    ctx.scaleBy(x: s, y: s)

    let body = CGPath(roundedRect: CGRect(x: 34, y: 40, width: 188, height: 176), cornerWidth: 34, cornerHeight: 34, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 12, color: cg(0, 0, 0, 0.38))
    ctx.addPath(body)
    ctx.setFillColor(cg(215, 222, 232))
    ctx.fillPath()
    ctx.restoreGState()

    fillLinearGradient(
        ctx,
        path: body,
        stops: [(0, cg(242, 245, 250)), (0.68, cg(205, 214, 228)), (1, cg(166, 178, 198))],
        start: CGPoint(x: 128, y: 40),
        end: CGPoint(x: 128, y: 216)
    )

    let lip = CGPath(roundedRect: CGRect(x: 34, y: 174, width: 188, height: 42), cornerWidth: 18, cornerHeight: 18, transform: nil)
    fillLinearGradient(
        ctx,
        path: lip,
        stops: [(0, cg(148, 160, 180)), (1, cg(112, 124, 145))],
        start: CGPoint(x: 128, y: 174),
        end: CGPoint(x: 128, y: 216)
    )
    let slot = CGPath(roundedRect: CGRect(x: 64, y: 191, width: 128, height: 8), cornerWidth: 4, cornerHeight: 4, transform: nil)
    ctx.addPath(slot)
    ctx.setFillColor(cg(38, 46, 64))
    ctx.fillPath()
    ctx.fillEllipse(in: CGRect(x: 182, y: 192.5, width: 5, height: 5))

    let visor = CGPath(roundedRect: CGRect(x: 70, y: 74, width: 116, height: 74), cornerWidth: 24, cornerHeight: 24, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: cg(15, 23, 42, 0.25))
    ctx.addPath(visor)
    ctx.setFillColor(cg(10, 14, 24))
    ctx.fillPath()
    ctx.restoreGState()

    fillLinearGradient(ctx, path: visor, stops: [(0, cg(10, 14, 24)), (1, cg(22, 30, 52))], start: CGPoint(x: 128, y: 74), end: CGPoint(x: 128, y: 148))
    ctx.addPath(visor)
    ctx.setStrokeColor(cg(125, 211, 252, 0.45))
    ctx.setLineWidth(1.4)
    ctx.strokePath()

    let face = CGMutablePath()
    face.move(to: CGPoint(x: 93, y: 109))
    face.addQuadCurve(to: CGPoint(x: 111, y: 109), control: CGPoint(x: 102, y: 95))
    face.move(to: CGPoint(x: 145, y: 109))
    face.addQuadCurve(to: CGPoint(x: 163, y: 109), control: CGPoint(x: 154, y: 95))
    face.move(to: CGPoint(x: 113, y: 124))
    face.addQuadCurve(to: CGPoint(x: 143, y: 124), control: CGPoint(x: 128, y: 137))

    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(face)
    ctx.setStrokeColor(cg(125, 211, 252, 0.30))
    ctx.setLineWidth(9.0)
    ctx.strokePath()
    ctx.addPath(face)
    ctx.setStrokeColor(cg(165, 236, 255))
    ctx.setLineWidth(5.2)
    ctx.strokePath()

    ctx.restoreGState()
}

private func writeIconset(named name: String, draw: (CGRect, CGContext) -> Void) throws {
    let iconsetDir = outDir.appendingPathComponent("\(name).iconset", isDirectory: true)
    try? fm.removeItem(at: iconsetDir)
    try fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

    let specs: [(String, CGFloat)] = [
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
        try renderPNG(
            to: iconsetDir.appendingPathComponent(filename),
            width: px,
            height: px,
            scale: 1.0
        ) { ctx, size in
            draw(CGRect(origin: .zero, size: size), ctx)
        }
    }
}

// MARK: - Generate Outputs

try renderPNG(
    to: outDir.appendingPathComponent("dmg-background-1x.png"),
    width: 660,
    height: 420,
    scale: 1.0
) { ctx, size in
    drawOptionCBackground(ctx: ctx, bounds: CGRect(origin: .zero, size: size), version: version)
}

try renderPNG(
    to: outDir.appendingPathComponent("dmg-background-2x.png"),
    width: 660,
    height: 420,
    scale: 2.0
) { ctx, size in
    drawOptionCBackground(ctx: ctx, bounds: CGRect(origin: .zero, size: size), version: version)
}

try writeIconset(named: "VolumeIcon", draw: drawModernVolumeIcon)
try writeIconset(named: "AppIconFallback", draw: drawModernTomoIcon)
