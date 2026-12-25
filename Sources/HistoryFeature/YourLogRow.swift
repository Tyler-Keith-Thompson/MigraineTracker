import DesignSystem
import MigraineLog
import SwiftUI

// A row rather than the list itself, so the screen holds the charts alone and doesn't scroll
// through a long log to reach them.
/// The row near the foot of History that opens the log: "Your log (3)", counting the entries the filter
/// shows, or "Your log" while they aren't known; under it, once a deletion failed, that it did, as
/// the log says, so the failure still shows once the person has gone back from the log.
struct YourLogRow: View {
    /// How many entries the filter shows, or nil while they aren't known.
    let count: Int?
    /// The entry the last deletion couldn't remove, or nil.
    let failedDeletion: MigraineEntry?
    /// Opens the log.
    let open: () -> Void
    @ScaledSpacing(.betweenItems) private var itemSpacing
    // A row's target, as tall as a button's at the least.
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 44

    // Spelled out, as the private spacings would make the memberwise one private.
    init(count: Int?, failedDeletion: MigraineEntry?, open: @escaping () -> Void) {
        self.count = count
        self.failedDeletion = failedDeletion
        self.open = open
    }

    var body: some View {
        let title = count.map { "Your log (\($0))" } ?? "Your log"
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            Button(action: open) {
                HStack(spacing: itemSpacing) {
                    Text(title)
                        .font(.sectionHeading)
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.bodyEmphasized)
                        .foregroundStyle(Color.inkMuted)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: rowHeight)
                .padding(.vertical, .betweenItems)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityHint("Shows every entry you logged, newest first")
            .accessibilityIdentifier("yourLog")
            if let failedDeletion {
                Text("That \(failedDeletion.kind.name) wasn't deleted. Try again.")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.signal)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, .betweenItems)
                    .accessibilityIdentifier("logDeleteFailure")
            }
        }
    }
}
