import Afluent
import DependencyInjection
import Foundation

// In the Keychain rather than a file in an App Group container: the report holds the migraine risk,
// which is health data, and the Keychain encrypts its items under keys the hardware holds. A shared
// Keychain group is also open to a device build signed with the team's wildcard profile, which an
// App Group isn't. Rejected: the report sealed with EnvelopeEncryption's data key in an App Group
// file, which still needs the App Group, and the data key moved into a group the widget shares.
// The item is a binary property list of the application context, so a report reads back exactly as
// the watch received it. The Keychain replaces it whole, so a write cut short leaves the last one.
/// The report kept in the Keychain group the watch app shares with its widget extension.
struct _KeychainPressureReportStore: PressureReportStore {
    @ConstructorInjected(Container.watchTransferKeychain) private var keychain: SharedKeychain

    func keep(_ report: PressureReport) -> any AsynchronousUnitOfWork<Void> {
        let keychain = keychain
        return DeferredTask { try Self.write(report, to: keychain) }
    }

    func newest() -> any AsynchronousUnitOfWork<PressureReport?> {
        let keychain = keychain
        return DeferredTask { try Self.read(from: keychain) }
    }

    /// Keeps `report` in `keychain`.
    private static func write(_ report: PressureReport, to keychain: SharedKeychain) throws(PressureReportStoreError) {
        do {
            let bytes = try PropertyListEncoder.binary.encode(report.applicationContext)
            try keychain.set(bytes, account: account)
        } catch {
            throw .cannotSave
        }
    }

    /// The report `keychain` holds: none when no item was ever kept.
    private static func read(from keychain: SharedKeychain) throws(PressureReportStoreError) -> PressureReport? {
        do {
            guard let bytes = try keychain.data(account: account) else { return nil }
            let context = try PropertyListDecoder().decode([String: Data].self, from: bytes)
            return try PressureReport(applicationContext: context)
        } catch {
            throw .cannotRead
        }
    }
}

extension _KeychainPressureReportStore {
    /// The account the report is kept under.
    fileprivate static let account = "pressureReport"
}

extension PropertyListEncoder {
    /// An encoder that writes binary property lists.
    fileprivate static var binary: PropertyListEncoder {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return encoder
    }
}
