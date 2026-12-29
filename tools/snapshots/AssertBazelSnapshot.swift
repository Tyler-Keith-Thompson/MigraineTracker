import Foundation
import IssueReporting
import SnapshotTesting
import UIKit

// Adapted from https://gist.github.com/daltonclaybrook/38bce5fd9b8a150952c924fc1045b12c
//
// SnapshotTesting finds reference images using #filePath. rules_swift compiles sources with paths relative to the
// execroot, and iOS tests run inside the simulator with its data directory as the working directory, so the default
// location ends up somewhere in the simulator rather than in the repo. Disabling the sandbox doesn't change either of
// those things. Instead, references are read from a Snapshots.bundle packaged into the test bundle, recorded into the
// workspace when SNAPSHOT_REFERENCE_ROOT is set (see `just record-snapshots`), and failures are written to the test
// outputs.
//
// The strategies for a view controller move it into a window of their own, with the traits and safe area asked for,
// and draw its layers (CALayer.render(in:)) after one layout. What they draw there depends on how far the view had got
// in the test's own window, so that is settled here, rather than left to when the test asks:
//
// - A scroll view inside a NavigationStack keeps the safe area it was first laid out with. One first laid out after the
//   move, such as that of a page pushed in the same turn of the run loop, stands higher than one laid out before it (by
//   the 8 points between an iPhone 16 Pro's safe area and its status bar). So the view is laid out in its own window
//   first.
// - SwiftUI works out a page a NavigationStack pushes with the window's traits, then again with the stack's
//   environment. The second time each text's layer gets its new frame, but about one in 20,000 keeps its old words, at
//   the old text size. In a window with the image's traits both are the same, so other traits are reported.
// - SwiftUI can draw a large symbol white and leave its color to the render server, which render(in:) leaves out. A text
//   size or color scheme that changes with the move has it drawn again in its color, but the window has the image's, so
//   redrawsSymbols marks the drawn layers for display. It is asked for rather than always done because text drawn again
//   can be a level of 255 off, which SnapshotTesting can fail even with a perceptualPrecision under 1.
/// Compares a value with its reference image, or records it, as SnapshotTesting's `assertSnapshot` does.
///
/// A view controller shown in a window is laid out there first. That window needs the text size, color scheme and size
/// classes the image is taken with (`window.traitOverrides`, set before `rootViewController`), or an issue is recorded.
///
/// An image matches a reference of its size when no channel of a pixel is more than 2 levels of 255 off, however precise
/// `snapshotting` is, as no one can see that.
///
/// - Parameter redrawsSymbols: Whether symbols are drawn again for the image, for a view whose large ones come out white.
@MainActor
public func assertBazelSnapshot<Value, Format>(
    of value: @autoclosure () throws -> Value,
    as snapshotting: Snapshotting<Value, Format>,
    named name: String? = nil,
    redrawsSymbols: Bool = false,
    record: SnapshotTestingConfiguration.Record? = nil,
    timeout: TimeInterval = 5,
    fileID: StaticString = #fileID,
    filePath: StaticString = #filePath,
    testName: String = #function,
    line: UInt = #line,
    column: UInt = #column
) {
    let environment = ProcessInfo.processInfo.environment
    if let outputs = environment["TEST_UNDECLARED_OUTPUTS_DIR"] {
        setenv("SNAPSHOT_ARTIFACTS", outputs, 1)
    }
    let value = Result { try value() }
    let hosted = try? value.get() as? UIViewController
    if let hosted, let window = hosted.view.window {
        window.layoutIfNeeded()
        if redrawsSymbols { hosted.view.layer.setNeedsDisplayWhereDrawn() }
    }
    let traitChange = hosted.flatMap(TraitChange.init(in:))
    let failure = verifySnapshot(
        of: try value.get(),
        as: snapshotting.toleratingInvisibleDifferences(),
        named: name,
        record: record,
        snapshotDirectory: snapshotDirectory(for: URL(filePath: "\(filePath)"), in: environment),
        timeout: timeout,
        fileID: fileID,
        file: filePath,
        testName: testName,
        line: line,
        column: column
    )
    if let change = traitChange?.description {
        reportIssue(
            "The window has other traits than the image; set them on window.traitOverrides: \(change)",
            fileID: fileID, filePath: filePath, line: line, column: column
        )
    }
    if let failure {
        reportIssue(failure, fileID: fileID, filePath: filePath, line: line, column: column)
    }
}

/// The traits a view controller shown in a window is drawn with in another one, where they aren't its window's.
@MainActor
private final class TraitChange {
    private let shown: UITraitCollection
    private(set) var description: String?

    /// Watches the traits of `controller`; nil when no window shows it, as nothing was drawn before the image then.
    init?(in controller: UIViewController) {
        guard controller.view.window != nil else { return nil }
        shown = controller.traitCollection
        controller.view.registerForTraitChanges(
            [UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self, UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]
        ) { [weak self] (view: UIView, _: UITraitCollection) in
            self?.record(view)
        }
    }

    private func record(_ view: UIView) {
        guard view.window != nil, description == nil else { return }
        let drawn = view.traitCollection
        let changes = [
            shown.preferredContentSizeCategory == drawn.preferredContentSizeCategory
                ? nil : "text size \(shown.preferredContentSizeCategory.rawValue) to \(drawn.preferredContentSizeCategory.rawValue)",
            shown.userInterfaceStyle == drawn.userInterfaceStyle
                ? nil : "style \(shown.userInterfaceStyle.rawValue) to \(drawn.userInterfaceStyle.rawValue)",
            shown.horizontalSizeClass == drawn.horizontalSizeClass
                ? nil : "horizontal size class \(shown.horizontalSizeClass.rawValue) to \(drawn.horizontalSizeClass.rawValue)",
            shown.verticalSizeClass == drawn.verticalSizeClass
                ? nil : "vertical size class \(shown.verticalSizeClass.rawValue) to \(drawn.verticalSizeClass.rawValue)"
        ].compactMap(\.self)
        description = changes.isEmpty ? nil : changes.joined(separator: ", ")
    }
}

private func snapshotDirectory(for file: URL, in environment: [String: String]) -> String? {
    let fileName = file.deletingPathExtension().lastPathComponent
    if let root = environment["SNAPSHOT_REFERENCE_ROOT"] {
        return URL(filePath: file.relativePath, relativeTo: URL(filePath: root, directoryHint: .isDirectory))
            .deletingLastPathComponent()
            .appending(path: "__Snapshots__")
            .appending(path: fileName)
            .path()
    }
    guard let snapshots = Bundle(for: CurrentBundleFinder.self).url(forResource: "Snapshots", withExtension: "bundle") else {
        return nil
    }
    let directory = snapshots.appending(path: "__Snapshots__").appending(path: fileName)
    return FileManager.default.fileExists(atPath: directory.path()) ? directory.path() : nil
}

private final class CurrentBundleFinder { }

/// A layer that draws its contents, as SwiftUI's do.
private final class DrawnLayer: CALayer {
    override func draw(in context: CGContext) {
        context.fillEllipse(in: bounds)
    }
}

extension CALayer {
    /// Marks the layer and those under it for display, but for the ones that hold an image, as small symbols do: marking
    /// one empties it.
    @MainActor
    fileprivate func setNeedsDisplayWhereDrawn() {
        // UIKit doesn't say which contents were drawn, so they are told by the type a layer drawn here gets.
        // It is a large one, as Core Animation keeps a small drawing as an image.
        let drawn = DrawnLayer()
        drawn.bounds = CGRect(x: 0, y: 0, width: 256, height: 256)
        drawn.display()
        setNeedsDisplay(whereContentsAre: drawn.contents.map { CFGetTypeID($0 as CFTypeRef) })
    }

    @MainActor
    private func setNeedsDisplay(whereContentsAre drawn: CFTypeID?) {
        if let contents, CFGetTypeID(contents as CFTypeRef) == drawn { setNeedsDisplay() }
        sublayers?.forEach { $0.setNeedsDisplay(whereContentsAre: drawn) }
    }
}
