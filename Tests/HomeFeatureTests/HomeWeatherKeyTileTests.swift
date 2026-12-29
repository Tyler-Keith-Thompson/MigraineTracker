import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import AllWeatherChart
@testable import HomeFeature

// The key under Home's chart of all the weather by itself, drawn to an image. A tile's ground is what
// can be tapped, and the gaps between tiles are clear, so the runs of pixels that aren't are the tiles' sizes.
@MainActor
@Suite(.serialized)
struct HomeWeatherKeyTileTests {
    // An iPad's narrowest window, an iPhone SE and the standard iPhone, between the margins.
    @Test(
        "Every tile of the seven is at least 44 by 44 points, whatever the width and the text size",
        arguments: [280, 335, 353] as [CGFloat],
        [DynamicTypeSize.xSmall, .large, .xxxLarge, .accessibility1, .accessibility5]
    )
    func everyTileIsAtLeast44PointsBothWays(width: CGFloat, textSize: DynamicTypeSize) throws {
        let series: [(OverlaidSeries, String)] = [
            (.weather(.pressure), "29.92"), (.barometer, "29.57"), (.weather(.temperature), "55°F"), (.weather(.humidity), "46%"),
            (.weather(.airQuality), "AQI 42"), (.health(.sleep), "5h\u{00A0}12m"), (.health(.heartRateVariability), "38\u{00A0}ms")
        ]
        let entries = series.map {
            AllWeatherWords.CompactEntry(series: $0.0, value: $0.1, isCurrent: true, spoken: $0.1, isDrawn: true)
        }
        // Fine enough to tell 44 points from less; coarser where the key is too tall for an image that fine.
        let scale: CGFloat = textSize.isAccessibilitySize ? 4 : 10

        let sut = HomeWeatherKey(entries: entries, forward: .constant([])).frame(width: width).dynamicTypeSize(textSize)
        let renderer = ImageRenderer(content: sut)
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        var alpha = [UInt8](repeating: 0, count: image.width * image.height)
        let context = try #require(CGContext(
            data: &alpha, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        // The stretches of `pixels` wholly covered.
        func runs(_ pixels: [UInt8]) -> [Range<Int>] {
            pixels.indices.split { pixels[$0] < 255 }.compactMap { run in run.first.map { $0 ..< $0 + run.count } }
        }
        // Down the middle of the first tile, then across the middle of each row found.
        let first = try #require(runs((0 ..< image.width).map { alpha[Int(22 * scale) * image.width + $0] }).first)
        let middle = (first.lowerBound + first.upperBound) / 2
        let rows = runs((0 ..< image.height).map { alpha[$0 * image.width + middle] })
        let tiles = rows.flatMap { row in
            let across = (row.lowerBound + row.upperBound) / 2
            return runs((0 ..< image.width).map { alpha[across * image.width + $0] })
        }

        #expect(tiles.count == entries.count)
        #expect(rows.allSatisfy { CGFloat($0.count) >= 44 * scale })
        #expect(tiles.allSatisfy { CGFloat($0.count) >= 44 * scale })
    }

    // The seven stand in one row on every iPhone at the default text size, so the screen under them stays where it is.
    @Test(arguments: [335, 353] as [CGFloat])
    func valuesOfAnyLengthLeaveTheKeysHeightAsItIs(width: CGFloat) {
        func height(_ value: String, _ textSize: DynamicTypeSize) -> CGFloat {
            let series: [OverlaidSeries] = [
                .weather(.pressure), .barometer, .weather(.temperature), .weather(.humidity), .weather(.airQuality), .health(.sleep),
                .health(.heartRateVariability)
            ]
            let entries = series.map {
                AllWeatherWords.CompactEntry(series: $0, value: value, isCurrent: true, spoken: value, isDrawn: true)
            }
            return UIHostingController(rootView: HomeWeatherKey(entries: entries, forward: .constant([])).dynamicTypeSize(textSize))
                .sizeThatFits(in: CGSize(width: width, height: 2_000)).height
        }

        for textSize in [DynamicTypeSize.xSmall, .large, .xxxLarge, .accessibility1, .accessibility2, .accessibility3, .accessibility5] {
            #expect(height("—", textSize) == height("12h\u{00A0}45m", textSize))
        }
        #expect(height("—", .large) == 44)
    }
}
