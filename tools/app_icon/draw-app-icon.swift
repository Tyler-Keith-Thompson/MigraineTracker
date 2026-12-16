// Draws the app icon's three appearances into the app's Icon Composer bundle: `just app-icon`.
//
// The icon is a barometer dial with its needle swung toward falling pressure, the change the app
// watches for. It is drawn here in code rather than kept as a one-off image, so changing the
// icon means changing these numbers and running the recipe again. CoreGraphics and ImageIO come
// with macOS, so the script needs nothing installed.
//
// Usage: swift tools/app_icon/draw-app-icon.swift <AppIcon.icon/Assets directory>

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let side = 1024.0
// Lower than the middle: the dial is open at the bottom, so this centers what is drawn.
let center = CGPoint(x: 512, y: 440)
let dialRadius = 336.0
// The dial sweeps 240 degrees, open at the bottom like a gauge's face.
let sweepStart = 210.0
let sweepEnd = -30.0
// The needle points between two ticks on the low side of the dial: pressure falling.
let needleAngle = 165.0

struct Palette {
    let background: [CGColor]?
    let dial: CGColor
    let ticks: CGColor
    let needle: CGColor
    let hub: CGColor
}

func rgb(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(
        srgbRed: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255,
        alpha: alpha
    )
}

// Light: the dial on a deep night-blue gradient. Dark: iOS draws its own dark background, so the
// glyph alone, on transparency. Tinted: iOS tints by luminance, so the glyph in grays.
let appearances: [(file: String, palette: Palette)] = [
    ("AppIcon.png", Palette(
        background: [rgb(0x23345E), rgb(0x0B1226)],
        dial: rgb(0x5EEAD4), ticks: rgb(0xCFFAF3, 0.85), needle: rgb(0xFB7185), hub: rgb(0xF8FAFC)
    )),
    ("AppIcon-Dark.png", Palette(
        background: nil,
        dial: rgb(0x5EEAD4), ticks: rgb(0xCFFAF3, 0.85), needle: rgb(0xFB7185), hub: rgb(0xF8FAFC)
    )),
    ("AppIcon-Tinted.png", Palette(
        background: nil,
        dial: rgb(0xE5E5E5), ticks: rgb(0xBDBDBD), needle: rgb(0xFFFFFF), hub: rgb(0xA8A8A8)
    )),
]

func point(at degrees: Double, radius: Double) -> CGPoint {
    let radians = degrees * .pi / 180
    return CGPoint(x: center.x + radius * cos(radians), y: center.y + radius * sin(radians))
}

func draw(_ palette: Palette, in context: CGContext) {
    if let colors = palette.background,
       let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 1]) {
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: side), end: CGPoint(x: side, y: 0), options: [])
    }

    // The dial's arc.
    context.setLineCap(.round)
    context.setStrokeColor(palette.dial)
    context.setLineWidth(56)
    context.addArc(
        center: center, radius: dialRadius,
        startAngle: sweepStart * .pi / 180, endAngle: sweepEnd * .pi / 180, clockwise: true
    )
    context.strokePath()

    // Nine ticks inside the arc, the middle and the two ends longer.
    context.setStrokeColor(palette.ticks)
    for index in 0 ... 8 {
        let angle = sweepStart + (sweepEnd - sweepStart) * Double(index) / 8
        let major = index % 4 == 0
        context.setLineWidth(major ? 26 : 18)
        context.move(to: point(at: angle, radius: dialRadius - 70))
        context.addLine(to: point(at: angle, radius: dialRadius - (major ? 150 : 120)))
        context.strokePath()
    }

    // The needle: a long tapered blade from a short tail through the hub.
    let tip = point(at: needleAngle, radius: dialRadius - 86)
    let tail = point(at: needleAngle + 180, radius: 104)
    let leftBase = point(at: needleAngle + 90, radius: 34)
    let rightBase = point(at: needleAngle - 90, radius: 34)
    context.setFillColor(palette.needle)
    context.move(to: tip)
    context.addLine(to: leftBase)
    context.addLine(to: tail)
    context.addLine(to: rightBase)
    context.closePath()
    context.fillPath()

    // The hub over the needle's pivot.
    context.setFillColor(palette.hub)
    context.fillEllipse(in: CGRect(x: center.x - 58, y: center.y - 58, width: 116, height: 116))
    context.setFillColor(palette.needle)
    context.fillEllipse(in: CGRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48))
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
