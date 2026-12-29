import BazelSnapshotTesting
import SnapshotTesting
import Testing
import UIKit

// Which differences from its reference a picture may have. The reference is a square of 8 by 8 pixels, each channel at
// 100 of 255, and the strategy is the exact one, which refuses any difference by itself. Only the first test records it,
// as the others hold other pictures to it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct InvisibleDifferenceTests {
    @Test("The reference's own picture matches it")
    func same() throws {
        let image = try #require(UIImage(side: 8, levels: { _ in 100 }))

        assertBazelSnapshot(of: image, as: .image, named: "gray", testName: "square")
    }

    @Test("Every channel 2 levels off matches", arguments: [98, 102])
    func invisible(level: UInt8) throws {
        let image = try #require(UIImage(side: 8, levels: { _ in level }))

        #expect(image.pngData() != UIImage(side: 8, levels: { _ in 100 })?.pngData())
        assertBazelSnapshot(of: image, as: .image, named: "gray", record: .never, testName: "square")
    }

    // The first, a middle and the last pixel, one channel each.
    @Test("One channel of one pixel 3 levels off is reported", arguments: [0, 129, 254], [97, 103])
    func visible(channel: Int, level: UInt8) throws {
        let image = try #require(UIImage(side: 8, levels: { $0 == channel ? level : 100 }))

        withKnownIssue {
            assertBazelSnapshot(of: image, as: .image, named: "gray", record: .never, testName: "square")
        }
    }

    @Test("A picture of another size is reported")
    func otherSize() throws {
        let image = try #require(UIImage(side: 9, levels: { _ in 100 }))

        withKnownIssue {
            assertBazelSnapshot(of: image, as: .image, named: "gray", record: .never, testName: "square")
        }
    }

    @Test("A picture with no reference is reported")
    func noReference() throws {
        let image = try #require(UIImage(side: 8, levels: { _ in 100 }))

        withKnownIssue {
            assertBazelSnapshot(of: image, as: .image, named: "missing", record: .never, testName: "square")
        }
    }
}

extension UIImage {
    /// An opaque square in sRGB, each channel at the level `levels` gives for its place in the pixels' bytes.
    fileprivate convenience init?(side: Int, levels: (Int) -> UInt8) {
        let bytes = (0 ..< side * side * 4).map { $0 % 4 == 3 ? 255 : levels($0) }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                  width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                  shouldInterpolate: false, intent: .defaultIntent
              )
        else { return nil }
        self.init(cgImage: image)
    }
}
