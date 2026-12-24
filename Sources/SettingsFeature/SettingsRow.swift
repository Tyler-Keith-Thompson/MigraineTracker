import DesignSystem
import SwiftUI

// A plain row rather than a NavigationLink: the button sets the page SettingsView pushes, which
// ViewInspector can tap, and the row draws its own chevron in the screen's colors.
/// A row of the settings list: its page's name, the setting's value now in muted words trailing it,
/// and a chevron; the value goes under the name at the accessibility sizes, where beside it would
/// squeeze both into narrow columns.
struct SettingsRow: View {
    /// The name of the page the row pushes.
    let title: String
    /// What VoiceOver says the row does.
    let hint: String
    /// The identifier tests and the smoke test find the row by.
    let identifier: String
    /// What the row shows of the setting, "inHg · °F", or nil for a page that holds no setting.
    let value: String?
    /// What VoiceOver says of the setting, where the shown value abbreviates; the value otherwise.
    let spokenValue: String?
    /// Pushes the page.
    let action: () -> Void
    @ScaledSpacing(.betweenItems) private var spacing
    @ScaledSpacing(.withinItem) private var stackedSpacing
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ page: SettingsPage, value: String?, spokenValue: String? = nil, action: @escaping () -> Void) {
        self.init(title: page.title, hint: page.hint, identifier: page.identifier, value: value, spokenValue: spokenValue, action: action)
    }

    /// A row that pushes the page named `title`, which no ``SettingsPage`` lists, such as one a page
    /// pushes in turn.
    init(title: String, hint: String, identifier: String, value: String?, spokenValue: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.hint = hint
        self.identifier = identifier
        self.value = value
        self.spokenValue = spokenValue ?? value
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: spacing) {
                words
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.bodyEmphasized)
                    .foregroundStyle(Color.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: minimumHeight)
            .padding(.vertical, .betweenItems)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(spokenValue ?? "")
        .accessibilityHint(hint)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var words: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: stackedSpacing) {
                titleText
                valueText
            }
        } else {
            // The name keeps its line; a long value wraps under itself, at the trailing edge.
            HStack(alignment: .firstTextBaseline, spacing: spacing) {
                titleText
                    .layoutPriority(1)
                Spacer(minLength: 0)
                valueText
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private var titleText: some View {
        Text(title)
            .font(.bodyRegular)
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var valueText: some View {
        if let value {
            Text(value)
                .font(.bodyRegular)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(identifier)Value")
        }
    }
}
