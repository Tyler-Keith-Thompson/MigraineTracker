import Afluent
import DependencyInjection
import Foundation
import Mockable

/// The newest ``PressureReport``, kept where the watch's complications read it: the watch app keeps
/// each one the iPhone sends, and the widget extension reads it back.
@Mockable
public protocol PressureReportStore: Sendable {
    /// Keeps `report` in place of the one kept before, as work that runs when it is executed.
    ///
    /// - Parameter report: The newest report the iPhone sent.
    /// - Returns: Work that keeps the report, and throws ``PressureReportStoreError/cannotSave`` when
    ///   it couldn't be written, or `CancellationError` when it was cancelled. The report kept before
    ///   stays when it throws one of the store's errors.
    func keep(_ report: PressureReport) -> any AsynchronousUnitOfWork<Void>

    /// The report kept last, as work that runs when it is executed.
    ///
    /// - Returns: Work that yields the report, or `nil` when none was ever kept, and throws
    ///   ``PressureReportStoreError/cannotRead`` when the kept one couldn't be read, or
    ///   `CancellationError` when it was cancelled.
    func newest() -> any AsynchronousUnitOfWork<PressureReport?>
}

// An actor: the keeper writes one report at a time and the provider reads once a timeline, so the
// hops cost nothing that matters.
/// The report kept in memory, for as long as the store lives.
actor _PressureReportStore: PressureReportStore {
    /// The report kept last.
    private var kept: PressureReport?

    nonisolated func keep(_ report: PressureReport) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { await self.write(report) }
    }

    nonisolated func newest() -> any AsynchronousUnitOfWork<PressureReport?> {
        DeferredTask { await self.kept }
    }

    /// Keeps `report` in place of the one before.
    private func write(_ report: PressureReport) {
        kept = report
    }
}

extension Container {
    // Cached: the in-memory store holds the report, and a second one would miss what the first keeps.
    /// The newest report kept for the watch's complications: in memory, unless the app registers the
    /// Keychain store in its place.
    public static let pressureReportStore = Factory(scope: .cached) {
        _PressureReportStore() as PressureReportStore
    }

    // Unique: the store holds nothing; the Keychain holds the report.
    /// The report kept in the Keychain group the watch app shares with its widget extension, which
    /// both register as ``pressureReportStore``.
    ///
    /// The Keychain keeps it encrypted, on this device only, readable once the watch has been
    /// unlocked after starting, so the complications draw while it is locked.
    public static let pressureReportKeychainStore = Factory {
        _KeychainPressureReportStore() as PressureReportStore
    }
}
