import SnapshotTesting
import UIKit

// Once any byte differs, SnapshotTesting's perceptual check works out each color's distance with color management off,
// on the picture as it was drawn rather than as it is saved. It has reported a tenth of the scale for a plot whose
// saved pixels were 1 or 2 levels of 255 off, which drawing the same view again can give. So what it refuses is held to
// the saved levels before it counts. Rejected: a lower perceptualPrecision, which would let through changes a person
// sees, and running a failed test again, which would hide tests that are flaky for a reason.
extension Snapshotting {
    /// The same strategy, but for images whose differences no one can see: a picture its own diffing refuses still matches
    /// a reference of its size in pixels when every channel of every pixel is within 2 levels of 255.
    func toleratingInvisibleDifferences() -> Self {
        guard let diffing = diffing as? Diffing<UIImage> else { return self }
        var tolerant = diffing
        tolerant.diffV2 = { reference, image in
            guard let failure = diffing.diffV2(reference, image) else { return nil }
            return image.isIndistinguishable(from: reference) ? nil : failure
        }
        guard let tolerant = tolerant as? Diffing<Format> else { return self }
        var copy = self
        copy.diffing = tolerant
        return copy
    }
}

extension UIImage {
    /// The most levels of 255 a channel may be off.
    fileprivate static let invisibleLevels = 2

    /// Whether the image, as it is saved, has the pixels of `reference`, each channel within `invisibleLevels`.
    fileprivate func isIndistinguishable(from reference: UIImage) -> Bool {
        guard let saved = pngData().flatMap(UIImage.init(data:))?.cgImage, let expected = reference.cgImage,
              saved.width == expected.width, saved.height == expected.height,
              let actualLevels = saved.levels, let expectedLevels = expected.levels
        else { return false }
        return actualLevels.withUnsafeBufferPointer { actual in
            expectedLevels.withUnsafeBufferPointer { expected in
                // A while loop, as a for loop over the millions of levels takes seconds in a debug build.
                var index = 0
                while index < actual.count {
                    if abs(Int(actual[index]) - Int(expected[index])) > Self.invisibleLevels { return false }
                    index += 1
                }
                return true
            }
        }
    }
}

extension CGImage {
    /// Each pixel's red, green, blue and alpha in sRGB, 0 to 255, or nil when they can't be drawn.
    fileprivate var levels: [UInt8]? {
        var levels = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = levels.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return false }
            context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return isDrawn ? levels : nil
    }
}
