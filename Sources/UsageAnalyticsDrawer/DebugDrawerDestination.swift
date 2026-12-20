public import Afluent
import DebugDrawerAnalytics
public import Events
import Foundation
public import UsageAnalytics

/// The destination debug builds register: each record shows in the debug drawer's Analytics
/// plugin, with its event's properties and the screen it was tracked on.
///
/// The app links this module and registers the destination in debug builds alone, so a release
/// build holds none of it:
///
/// ```swift
/// #if DEBUG
///     Container.analyticsDestination.register { DebugDrawerDestination() }
/// #endif
/// ```
public struct DebugDrawerDestination: AnalyticsDestination {
    /// The destination that hands each record to the debug drawer.
    public init() {}

    public func receive(_ batch: [EventRecord]) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask {
            for record in batch {
                AnalyticsEvents.record(record.name, properties: record.drawerProperties, source: "Traffluent")
            }
        }
    }
}

extension EventRecord {
    /// The event's properties as the drawer shows them, by name, with the screen it was tracked
    /// on under `screen` when it was tracked on one.
    var drawerProperties: [String: AnalyticsValue] {
        var properties: [String: AnalyticsValue] = [:]
        if let screen = context[ScreenKey.self] {
            properties["screen"] = .string(screen)
        }
        // Every event the app tracks is Codable by name (@Event), so this reads each property; an
        // event that isn't shows its name alone.
        if let encodable = event as? any Encodable,
           let data = try? JSONEncoder().encode(encodable),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            properties.merge(object.mapValues(AnalyticsValue.init(converting:))) { _, property in property }
        }
        return properties
    }
}
