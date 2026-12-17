import DebugDrawer
import SwiftUI

/// The Sample Data plugin's section: what its model last did, the button that seeds a week and the
/// one that clears the history and the migraine log, each of which asks first.
struct SampleDataView: View {
    let model: SampleDataModel
    @State private var prompt = SampleDataPrompt.actions
    let inspection = Inspection<Self>()

    var body: some View {
        VStack(spacing: 0) {
            DebugDrawerSection {
                DebugDrawerKeyValueRow("Status", value: model.status.summary)
            } footer: {
                Text(
                    "Seeding adds a week ending now: the weather's pressure every hour, dropping 10 hPa over the last 12 hours, "
                        + "the barometer's every minute for the last three hours, and three migraines, one as the drop starts."
                )
            }
            switch prompt {
            case .actions:
                DebugDrawerActionRow {
                    Button("Seed a Week…") { prompt = .confirmingSeed }
                        .debugDrawerButtonStyle(.primary)
                        .disabled(model.status.isWorking)
                        .accessibilityLabel("Seed a Week…, asks before adding sample pressure and migraines")
                } trailing: {
                    Button("Clear History and Migraines…", role: .destructive) { prompt = .confirmingClear }
                        .debugDrawerButtonStyle(.destructive)
                        .disabled(model.status.isWorking)
                        .accessibilityLabel("Clear History and Migraines…, asks before deleting")
                }
            case .confirmingSeed:
                DebugDrawerSection {
                    Text(
                        "Add a week of sample pressure and three sample migraines to the real history and migraine log on this device? "
                            + "Only Clear removes them."
                    )
                    .debugDrawerFont(.body)
                }
                DebugDrawerActionRow {
                    Button("Cancel") { prompt = .actions }
                        .accessibilityLabel("Cancel, add no sample data")
                } trailing: {
                    Button("Add Sample Week") {
                        prompt = .actions
                        model.seed()
                    }
                    .debugDrawerButtonStyle(.primary)
                    .disabled(model.status.isWorking)
                    .accessibilityLabel("Add Sample Week to the history and migraine log")
                }
            case .confirmingClear:
                DebugDrawerSection {
                    Text("Delete every pressure reading and every migraine on this device? This can't be undone.")
                        .debugDrawerFont(.body)
                }
                DebugDrawerActionRow {
                    Button("Cancel") { prompt = .actions }
                        .accessibilityLabel("Cancel, keep the history and migraines")
                } trailing: {
                    Button("Delete All", role: .destructive) {
                        prompt = .actions
                        model.clear()
                    }
                    .debugDrawerButtonStyle(.destructive)
                    .disabled(model.status.isWorking)
                    .accessibilityLabel("Delete All pressure readings and migraines")
                }
            }
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }
}

/// What the section asks: nothing, with the two buttons, or whether to go on with seeding or
/// clearing.
enum SampleDataPrompt: Hashable {
    case actions
    case confirmingSeed
    case confirmingClear
}
