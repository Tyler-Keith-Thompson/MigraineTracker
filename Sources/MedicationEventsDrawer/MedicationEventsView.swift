import DebugDrawer
import Foundation
import HealthService
import SwiftUI

// Dates in ISO 8601 with the offset, to the second, so two events a second apart read apart and the
// time zone is never in doubt; the words for the status and schedule type are HealthKit's own case
// names, so what shows matches its header.
/// The Medication events entry's section: what its model read, a Refresh button, and each dose event
/// under its sample's short identifier, with its medication's letter, log status, schedule type and
/// every time it holds.
struct MedicationEventsView: View {
    let model: MedicationEventsModel
    @Environment(\.timeZone) private var timeZone
    let inspection = Inspection<Self>()

    var body: some View {
        VStack(spacing: 0) {
            DebugDrawerSection {
                DebugDrawerKeyValueRow("Read", value: summary)
            } footer: {
                Text(
                    "Every medication dose event Apple Health returns for the last 3 days, before Headfront filters them. "
                        + "Each medication is named by a letter in the order it first appears, never by its name."
                )
            }
            DebugDrawerActionRow {
                Button("Refresh") { model.refresh() }
                    .debugDrawerButtonStyle(.primary)
                    .disabled(model.state.isReading)
                    .accessibilityLabel("Refresh, reads the last 3 days of dose events again")
            }
            events
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var events: some View {
        if case .read(let events, _) = model.state {
            if events.isEmpty {
                DebugDrawerEmptyState("No dose events", systemImage: "pills") {
                    Text("Apple Health returned none for the last 3 days.")
                }
            }
            ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                DebugDrawerSection("Event \(event.sample)") {
                    DebugDrawerKeyValueRow("Medication", value: event.medication)
                    DebugDrawerKeyValueRow("Log status", value: event.logStatus.caseName)
                    DebugDrawerKeyValueRow("Schedule type", value: event.scheduleType.caseName)
                    DebugDrawerKeyValueRow("Start", value: formatted(event.start))
                    DebugDrawerKeyValueRow("End", value: formatted(event.end))
                    DebugDrawerKeyValueRow("Scheduled", value: event.scheduled.map(formatted) ?? "none")
                }
            }
        }
    }

    /// The status line.
    private var summary: String {
        switch model.state {
        case .notRead: "Not read yet"
        case .reading: "Reading…"
        case .read(let events, let interval):
            "\(events.count) \(events.count == 1 ? "event" : "events") from \(formatted(interval.start)) to \(formatted(interval.end))"
        case .readFailed(let error): "Reading failed: \(error)"
        }
    }

    /// `date` in ISO 8601, to the second, in the view's time zone.
    private func formatted(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone))
    }
}

extension StoredMedicationDose.LogStatus {
    /// The name of HealthKit's case this status was read from.
    fileprivate var caseName: String {
        switch self {
        case .notInteracted: "notInteracted"
        case .notificationNotSent: "notificationNotSent"
        case .snoozed: "snoozed"
        case .taken: "taken"
        case .skipped: "skipped"
        case .notLogged: "notLogged"
        }
    }
}

extension MedicationDose.ScheduleType {
    /// The name of HealthKit's case this schedule type was read from.
    fileprivate var caseName: String {
        switch self {
        case .asNeeded: "asNeeded"
        case .schedule: "schedule"
        }
    }
}
