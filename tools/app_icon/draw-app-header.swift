// Draws the App Store product page header (fastlane/header/AppStoreHeader.png): `just app-header`.
//
// The header is the icon's weather map widened to 21:9: the low, its isobars and its cold front in
// the middle, at the size the art safe area holds, over fainter isobars of the wider map running
// off every edge, on the icon's night slate. The geometry is the icon's (draw-app-icon.swift),
// copied rather than shared, since a Swift script can't import another; change both together.
// App Store Connect's spec: 3840 x 1646 PNG, no alpha, key art inside 1646 x 661 at (1097, 493)
// from the top left.
//
// Usage: swift tools/app_icon/draw-app-header.swift <output .png>

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let width = 3840.0
let height = 1646.0
// The safe area's center, in CoreGraphics' bottom-left coordinates.
let safeCenter = CGPoint(x: 1097 + 1646 / 2, y: height - (493 + 661 / 2))

struct Isobar {
    let radius: Double
    let width: Double
    let alpha: Double
}

let isobars = [
    Isobar(radius: 110, width: 58, alpha: 1),
    Isobar(radius: 250, width: 46, alpha: 0.85),
    Isobar(radius: 400, width: 38, alpha: 0.6),
    Isobar(radius: 560, width: 32, alpha: 0.38),
]
// The wider map's rings, beyond the icon's, fading out.
let outerIsobars = [
    Isobar(radius: 740, width: 28, alpha: 0.24),
    Isobar(radius: 940, width: 26, alpha: 0.16),
    Isobar(radius: 1160, width: 24, alpha: 0.1),
    Isobar(radius: 1400, width: 22, alpha: 0.07),
    Isobar(radius: 1680, width: 20, alpha: 0.05),
    Isobar(radius: 2000, width: 20, alpha: 0.04),
    Isobar(radius: 2360, width: 20, alpha: 0.03),
]

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(
        srgbRed: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255,
        alpha: 1
    )
}

let isobarColor = rgb(0x7FB2F0)
let frontColor = rgb(0xB9D5F7)
let centerColor = rgb(0xE6E9EF)

// The icon's 1024-point art, in its own coordinates.
let low = CGPoint(x: 430, y: 470)

func radius(of isobar: Isobar, at angle: Double) -> Double {
    let reach = min(isobar.radius, 560) / 560
    let lean = 1 + 0.16 * reach * cos(2 * (angle - .pi / 4))
    let trough = 1 + 0.18 * reach * exp(-pow(remainder(angle - .pi / 4, 2 * .pi) / 0.55, 2))
    return isobar.radius * lean * trough
}

func center(of isobar: Isobar) -> CGPoint {
    let drift = 0.2 * min(isobar.radius, 560)
    return CGPoint(x: low.x - drift * cos(.pi / 4), y: low.y - drift * sin(.pi / 4))
}

func isobarPath(_ isobar: Isobar) -> CGPath {
    let path = CGMutablePath()
    let steps = 720
    let middle = center(of: isobar)
    for step in 0 ..< steps {
        let angle = Double(step) / Double(steps) * 2 * .pi
        let distance = radius(of: isobar, at: angle)
        let point = CGPoint(x: middle.x + distance * cos(angle), y: middle.y + distance * sin(angle))
        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    path.closeSubpath()
    return path
}

let frontStart = CGPoint(x: 560, y: 600)
let frontControl = CGPoint(x: 700, y: 800)
let frontEnd = CGPoint(x: 1060, y: 880)

func frontPoint(at t: Double) -> CGPoint {
    let u = 1 - t
    return CGPoint(
        x: u * u * frontStart.x + 2 * u * t * frontControl.x + t * t * frontEnd.x,
        y: u * u * frontStart.y + 2 * u * t * frontControl.y + t * t * frontEnd.y
    )
}

func stroke(_ rings: [Isobar], in context: CGContext) {
    for isobar in rings.reversed() {
        context.saveGState()
        context.setAlpha(isobar.alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setStrokeColor(isobarColor)
        context.setLineWidth(isobar.width)
        context.addPath(isobarPath(isobar))
        context.strokePath()
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: draw-app-header.swift <output .png>\n".utf8))
    exit(64)
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])

guard let context = CGContext(
    data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
    // sRGB is built into CoreGraphics, so the named space always exists.
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else {
    FileHandle.standardError.write(Data("could not make a drawing context\n".utf8))
    exit(1)
}

if let gradient = CGGradient(
    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
    colors: [rgb(0x1E2A40), rgb(0x0F1622)] as CFArray, locations: [0, 1]
) {
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: width, y: 0), options: [])
}

// The icon's art scaled so its front and inner rings fit the safe area's height, the low at the
// safe area's center.
let scale = 0.62
context.translateBy(x: safeCenter.x, y: safeCenter.y)
context.scaleBy(x: scale, y: scale)
context.translateBy(x: -(low.x + 120), y: -(low.y + 100))
context.setLineCap(.round)
context.setLineJoin(.round)

stroke(outerIsobars + isobars, in: context)

context.setStrokeColor(frontColor)
context.setLineWidth(40)
context.move(to: frontStart)
context.addQuadCurve(to: frontEnd, control: frontControl)
context.strokePath()
context.setFillColor(frontColor)
for t in [0.28, 0.58] {
    let base = frontPoint(at: t)
    let ahead = frontPoint(at: t + 0.09)
    let behind = frontPoint(at: t - 0.09)
    let dx = ahead.x - behind.x
    let dy = ahead.y - behind.y
    let length = (dx * dx + dy * dy).squareRoot()
    let normal = CGPoint(x: dy / length, y: -dx / length)
    let tip = CGPoint(x: base.x + normal.x * 110, y: base.y + normal.y * 110)
    context.move(to: ahead)
    context.addLine(to: tip)
    context.addLine(to: behind)
    context.closePath()
    context.fillPath()
}
context.setFillColor(centerColor)
context.fillEllipse(in: CGRect(x: low.x - 46, y: low.y - 46, width: 92, height: 92))

guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    FileHandle.standardError.write(Data("could not write \(url.path)\n".utf8))
    exit(1)
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("could not write \(url.path)\n".utf8))
    exit(1)
}
print("wrote \(url.path)")
