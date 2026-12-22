import Afluent
import CloudSync
import DesignSystem
import os
import SwiftUI
import SwiftUITracking
import Trackers
import UsageAnalytics

/// The settings screen's switch that syncs the person's log and pressure history with their other
/// devices: a heading, one line on what it does, a large row that turns it on and off, and where syncing stands in plain
/// words.
///
/// It is on until the person turns it off. Turning it off stops syncing; turning it on again syncs
/// with the iCloud account the device is signed in to now. Where syncing stands follows each pass
/// that ends while the section shows. When syncing can't run (no iCloud
/// account, iCloud full or out of reach, another account), the words say why, and that everything
/// still works on this device.
struct SyncSection: View {
    private static let logger = Logger(subsystem: "SettingsFeature", category: "SyncSection")
    /// Where the switch stands, the settings' own.
    @Binding var step: SyncStep
    // The settings' own, resolved in their container: SwiftUI builds this section from their
    // `body`, outside any container.
    /// The sync the switch turns on and off.
    let deviceSync: DeviceSync
    // Given by SettingsView rather than read from the environment here: ViewInspector builds a child
    // view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's.
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @Environment(\.tracker) private var tracker

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text("Your other devices")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("""
                Keeps your log and pressure history the same on each device signed in to your iCloud \
                account, sealed so only your devices can read them.
                """)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            switchRow
            Text(step.words(deviceName: deviceName))
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("syncStatus")
        }
        // The work starts from the step, so the switch is drawn as it was flipped before the change
        // runs. Leaving the settings mid-change stops only the wait for it: the change runs to its
        // end. Leaving mid-check cancels that pass, which the next one at the front makes up for.
        .task(id: step) {
            await work(from: step)
        }
        // A pass the app runs meanwhile, as it comes to the front, says where syncing stands too.
        .task {
            for await status in deviceSync.statusUpdates() where step.takesUpdates {
                step = .settled(status)
            }
        }
    }

    private var switchRow: some View {
        SwitchRow(title: "Sync with your other devices", isOn: step.isOn, identifier: "syncSwitch") {
            let enabled = !step.isOn
            tracker.track(SyncSwitched(enabled: enabled))
            step = .changing(enabled: enabled)
        }
        // While a pass or a change runs: the row answers once it ends.
        .disabled(!step.isSettled)
    }

    /// Runs the pass or the change `step` calls for, and shows where syncing stands after it.
    private func work(from step: SyncStep) async {
        let work: any AsynchronousUnitOfWork<SyncStatus>
        switch step {
        case .checking:
            work = deviceSync.run()
        case .changing(let enabled):
            work = deviceSync.setEnabled(enabled)
        case .settled:
            return
        }
        let status: SyncStatus
        do {
            status = try await work.execute()
        } catch {
            // Only cancellation is thrown: the settings went away meanwhile.
            Self.logger.debug("Syncing was cancelled")
            return
        }
        guard !Task.isCancelled else { return }
        self.step = .settled(status)
    }
}

/// Where the sync section stands: checking, changing, or where syncing stands.
enum SyncStep: Hashable {
    /// No pass has ended this launch: one runs.
    case checking
    /// The person flipped the switch: the change runs.
    case changing(enabled: Bool)
    /// Where the last pass or change left syncing.
    case settled(SyncStatus)

    /// Where the section starts: where the last pass left syncing, or checking before one ended.
    init(_ status: SyncStatus?) {
        self = status.map(SyncStep.settled) ?? .checking
    }

    /// Whether the switch shows on.
    var isOn: Bool {
        switch self {
        case .checking: true
        case .changing(let enabled): enabled
        case .settled(let status): status != .off
        }
    }

    /// Whether nothing runs, so the switch can be flipped.
    var isSettled: Bool {
        if case .settled = self { true } else { false }
    }

    // Not while changing: a pass that ended before the change says nothing of it, and the change
    // says where it left syncing as it ends.
    /// Whether where another pass left syncing shows.
    var takesUpdates: Bool {
        if case .changing = self { false } else { true }
    }

    /// What the section says, calling this device `deviceName` ("iPhone" or "iPad").
    func words(deviceName: String) -> String {
        switch self {
        case .checking, .changing: "Checking…"
        case .settled(let status): status.words(deviceName: deviceName)
        }
    }
}

extension SyncStatus {
    /// What the section says of the sync's state, calling this device `deviceName`.
    fileprivate func words(deviceName: String) -> String {
        let stillWorks = "Everything still works on this \(deviceName)."
        return switch self {
        case .off: "Off. Your log and history stay on this \(deviceName)."
        case .waitingForKey: "Starts once your devices share their key."
        case .syncing: "Syncing with your other devices."
        case .noAccount: "Not syncing: this \(deviceName) isn't signed in to iCloud. \(stillWorks)"
        case .notSyncing(.iCloudFull): "Not syncing: iCloud is full. \(stillWorks)"
        case .notSyncing(.offline): "Not syncing: iCloud can't be reached right now. \(stillWorks) Headfront tries again later."
        case .notSyncing(.otherAccount):
            "Not syncing: this \(deviceName) is signed in to another iCloud account. Turn sync off and on to sync with it. \(stillWorks)"
        case .notSyncing(.restricted):
            "Not syncing: a restriction on this \(deviceName), such as Screen Time, keeps Headfront from iCloud. \(stillWorks)"
        case .notSyncing(.unavailable): "Not syncing: iCloud isn't available right now. \(stillWorks) Headfront tries again later."
        }
    }
}
