import DebugDrawer
import Foundation
import SwiftUI

/// The Send a test crash report entry's section: what the last send did and the button that sends.
struct TestCrashReportView: View {
    let model: TestCrashReportModel

    var body: some View {
        VStack(spacing: 0) {
            DebugDrawerSection {
                DebugDrawerKeyValueRow("Last", value: summary)
            } footer: {
                Text(
                    "Sends a non-fatal error named by the time, which Sentry lists under the release a minute or so later. "
                        + "Crash reporting runs only while Share how you use Headfront is on."
                )
            }
            DebugDrawerActionRow {
                Button("Send a test crash report") { model.send(at: .now) }
                    .debugDrawerButtonStyle(.primary)
                    .disabled(model.state == .sending)
                    .accessibilityLabel("Send a test crash report to Sentry")
            }
        }
    }

    /// The status line.
    private var summary: String {
        switch model.state {
        case .notSent: "Nothing sent yet"
        case .sending: "Sending…"
        case .sent(let description): "Sent \(description)"
        case .stopped: "Not sent: crash reporting is off"
        }
    }
}
