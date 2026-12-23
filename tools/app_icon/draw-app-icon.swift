// Draws the app icon's three appearances into the app's Icon Composer bundle: `just app-icon`.
//
// The icon is a weather map's low: isobars, the lines of equal pressure, closing in around a low
// whose pull bends them toward one side, and a cold front, a line with its teeth, sweeping out of it.
// Falling pressure ahead of a front is what the app watches for. The lines are DesignSystem's front
// blue (its dark-mode value, which reads on the night slate) and the background its night surface,
// so the icon looks like the app. It is drawn here in code rather than kept as a one-off image, so
// changing the icon means changing these numbers and running the recipe again. CoreGraphics and
// ImageIO come with macOS, so the script needs nothing installed.
//
// Usage: swift tools/app_icon/draw-app-icon.swift <AppIcon.icon/Assets directory>

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let side = 1024.0
// CoreGraphics' origin is the bottom left: the low sits left of the middle and a little low, so
// the front has room to sweep up and right of it.
let low = CGPoint(x: 430, y: 470)

/// One isobar: its mean radius around the low, its width, and how strongly it is drawn.
struct Isobar {
    let radius: Double
    let width: Double
    let alpha: Double
}

// From the low out: the inner rings bold, so the shape holds at the size of a Settings row, the
// outer ones fainter and running off the edge, as a map's do.
let isobars = [
    Isobar(radius: 110, width: 58, alpha: 1),
    Isobar(radius: 250, width: 46, alpha: 0.85),
    Isobar(radius: 400, width: 38, alpha: 0.6),
    Isobar(radius: 560, width: 32, alpha: 0.38),
]

struct Palette {
    let background: [CGColor]?
    let isobar: CGColor
    let front: CGColor
    let center: CGColor
}

func rgb(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(
        srgbRed: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255,
        alpha: alpha
    )
}

// Light: the lines on the night slate, a little lighter at the top. Dark: iOS draws its own dark
// background, so the lines alone, on transparency. Tinted: iOS tints by luminance, so the lines in
// grays, the front and the low brightest.
let appearances: [(file: String, palette: Palette)] = [
    ("AppIcon.png", Palette(
        background: [rgb(0x1E2A40), rgb(0x0F1622)],
        isobar: rgb(0x7FB2F0), front: rgb(0xB9D5F7), center: rgb(0xE6E9EF)
    )),
    ("AppIcon-Dark.png", Palette(
        background: nil,
        isobar: rgb(0x7FB2F0), front: rgb(0xB9D5F7), center: rgb(0xE6E9EF)
    )),
    ("AppIcon-Tinted.png", Palette(
        background: nil,
        isobar: rgb(0xBDBDBD), front: rgb(0xFFFFFF), center: rgb(0xFFFFFF)
    )),
]

// An isobar's radius at `angle` around its own center: an oval leaning along the front, with a
// trough bent out toward the front's side, more so the farther out.
func radius(of isobar: Isobar, at angle: Double) -> Double {
    let reach = isobar.radius / 560
    let lean = 1 + 0.16 * reach * cos(2 * (angle - .pi / 4))
    let trough = 1 + 0.18 * reach * exp(-pow(remainder(angle - .pi / 4, 2 * .pi) / 0.55, 2))
    return isobar.radius * lean * trough
}

// Each ring's center drifts down and left of the low the farther out it is, so the lines crowd
// together on the front's side, where the pressure changes fastest, and spread on the other.
func center(of isobar: Isobar) -> CGPoint {
    let drift = 0.2 * isobar.radius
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

// The cold front: a curve from the low's edge out to the upper right, bowed toward the top, with
// triangles along its leading side, the way a map draws it.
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

func draw(_ palette: Palette, in context: CGContext) {
    if let colors = palette.background,
       let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 1]) {
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: side), end: CGPoint(x: side, y: 0), options: [])
    }

    context.setLineCap(.round)
    context.setLineJoin(.round)
    // Each ring drawn opaque in a layer that is then faded, so where the stroke meets itself it
    // doesn't darken into spots.
    for isobar in isobars.reversed() {
        context.saveGState()
        context.setAlpha(isobar.alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setStrokeColor(palette.isobar)
        context.setLineWidth(isobar.width)
        context.addPath(isobarPath(isobar))
        context.strokePath()
        context.endTransparencyLayer()
        context.restoreGState()
    }

    // The front's line, then its teeth on the side it moves toward (down and right).
    context.setStrokeColor(palette.front)
    context.setLineWidth(40)
    context.move(to: frontStart)
    context.addQuadCurve(to: frontEnd, control: frontControl)
    context.strokePath()
    context.setFillColor(palette.front)
    for t in [0.28, 0.58] {
        let base = frontPoint(at: t)
        let ahead = frontPoint(at: t + 0.09)
        let behind = frontPoint(at: t - 0.09)
        let dx = ahead.x - behind.x
        let dy = ahead.y - behind.y
        let length = (dx * dx + dy * dy).squareRoot()
        // The normal on the right of the line's direction, toward lower pressure's warm side.
        let normal = CGPoint(x: dy / length, y: -dx / length)
        let tip = CGPoint(x: base.x + normal.x * 110, y: base.y + normal.y * 110)
        context.move(to: ahead)
        context.addLine(to: tip)
        context.addLine(to: behind)
        context.closePath()
        context.fillPath()
    }

    // The low itself, a solid core.
    context.setFillColor(palette.center)
    context.fillEllipse(in: CGRect(x: low.x - 46, y: low.y - 46, width: 92, height: 92))
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: draw-app-icon.swift <AppIcon.icon/Assets directory>\n".utf8))
    exit(64)
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

for (file, palette) in appearances {
    // The light icon must be opaque (App Store Connect rejects an alpha channel); the dark and
    // tinted ones are drawn over transparency.
    let alpha: CGImageAlphaInfo = palette.background == nil ? .premultipliedLast : .noneSkipLast
    guard let context = CGContext(
        data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
        // sRGB is built into CoreGraphics, so the named space always exists.
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue
    ) else {
        FileHandle.standardError.write(Data("could not make a drawing context\n".utf8))
        exit(1)
    }
    draw(palette, in: context)
    let url = directory.appendingPathComponent(file)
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
}
