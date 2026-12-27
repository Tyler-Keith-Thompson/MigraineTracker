import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import os

/// Finds the kinds of pain the person has logged under names of their own, for Siri and Shortcuts to
/// offer.
struct NamedPainFinder: Sendable {
    // Never sent off the device (AGENTS.md, Logging): its lines are about what the person logs.
    private static let onDeviceLogger = Logger(subsystem: "SiriIntents", category: "OnDevice")

    @ConstructorInjected(Container.migraineLogStore) private var log: MigraineLogStore

    /// The names, each once however it was spelled, in order.
    ///
    /// - Throws: A ``/MigraineLog/MigraineLogError`` when the log can't be read, as before the device is
    ///   first unlocked, or `CancellationError`.
    func names() async throws -> [PainName] {
        do {
            let entries = try await log.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            return PainKind.Category.present(in: entries).compactMap {
                if case .other(let name) = $0.kind { name } else { nil }
            }
        } catch {
            Self.onDeviceLogger.notice("NamedPainFinder: the log couldn't be read: \(String(describing: error), privacy: .private)")
            throw error
        }
    }
}

extension Container {
    // Unique: it holds nothing of its own.
    /// Finds the kinds of pain logged under names of the person's own.
    static let namedPainFinder = Factory { NamedPainFinder() }
}
