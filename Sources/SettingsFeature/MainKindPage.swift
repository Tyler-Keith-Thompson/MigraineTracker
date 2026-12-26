import Announcements
import DesignSystem
import MigraineLog
import SwiftUI

/// The "Your main kind of pain" page: what the large button on Home and on the watch logs with one
/// tap, picked from a large choice for each kind, two to a row, one at the accessibility sizes.
///
/// Migraine until the person picks another of Migraine, Headache, Joint pain, Back pain and Other.
/// Other asks for a short name in a text field under the choices, and is picked once "Use this name"
/// takes the name; a name that won't do is said in words, and VoiceOver announces it. Once a kind is
/// picked, a line under the choices says one tap logs it now, and VoiceOver says it too.
struct MainKindPage: View {
    /// The main kind, the settings' own.
    @Binding var mainKind: PainKind
    /// Whether the name of another kind is being asked for, the settings' own.
    @Binding var naming: MainKindNaming
    /// The name typed for another kind, the settings' own.
    @Binding var otherName: String
    /// The pick made last, the settings' own.
    @Binding var lastPick: SettingsPick?
    // The settings' own, resolved in their container: SwiftUI builds this page from their `body`,
    // outside any container.
    /// The preference the main kind is kept in.
    let kindPreference: MainPainKindPreference
    /// Has VoiceOver say that a pick is in use, or why a name won't do.
    let announcements: AnnouncementService
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @ScaledSpacing(.betweenItems) private var fieldPadding
    @ScaledMetric(relativeTo: .body) private var fieldHeight: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        SettingsPageLayout(title: SettingsPage.mainKind.title) {
            VStack(alignment: .leading, spacing: rowSpacing) {
                Text("The large button on Home and on your watch logs it with one tap.")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadingReadableWidth()
                ChoiceRows(MainKindOption.allCases, columns: dynamicTypeSize.settingsChoiceColumns, spacing: rowSpacing) { option in
                    let title = option == .other ? mainKind.otherName.map { "Other: \($0)" } ?? "Other" : option.title
                    SettingsChoice(title: title, label: title, isSelected: option.holds(mainKind)) {
                        guard let kind = option.kind(keeping: mainKind) else {
                            naming = .open(problem: nil)
                            lastPick = nil
                            return
                        }
                        naming = .closed
                        pick(kind)
                    }
                }
                if case .open(let problem) = naming {
                    otherNameField(problem)
                }
                if lastPick == .mainKind {
                    SavedNote(mainKind.inUseWords)
                        .accessibilityIdentifier("settingsPickInUse")
                }
            }
        }
    }

    private func otherNameField(_ problem: InvalidPainName?) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        return VStack(alignment: .leading, spacing: rowSpacing) {
            TextField("Like sinus pain", text: $otherName)
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .padding(fieldPadding)
                .frame(minHeight: fieldHeight)
                .background(shape.fill(Color.raised))
                .overlay { shape.strokeBorder(Color.inkMuted, lineWidth: 1) }
                .submitLabel(.done)
                .onSubmit(useOtherName)
                .accessibilityLabel("Name of your main kind of pain")
                .accessibilityIdentifier("mainKindName")
            if let problem {
                Text(problem.words)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.signal)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadingReadableWidth()
                    .accessibilityIdentifier("mainKindNameProblem")
            }
            // As wide as its words: a full-width capsule is kept for a screen's one main action.
            Button(action: useOtherName) {
                Text("Use this name")
            }
            .buttonStyle(.compact)
            .tint(Color.front)
            .accessibilityLabel("Use this name")
            .accessibilityHint("Makes this your main kind of pain.")
        }
    }

    /// Picks another kind under the name typed, or says why the name won't do.
    private func useOtherName() {
        do throws(InvalidPainName) {
            let name = try PainName(otherName)
            otherName = name.description
            naming = .closed
            pick(.other(name: name))
        } catch {
            naming = .open(problem: error)
            announcements.announce(error.words)
        }
    }

    /// Shows `kind` as the main kind, keeps it and says so.
    private func pick(_ kind: PainKind) {
        mainKind = kind
        kindPreference.setKind(kind)
        lastPick = .mainKind
        announcements.announce(kind.inUseWords)
    }
}

/// Whether the name of another kind is being asked for.
enum MainKindNaming: Equatable {
    /// It isn't.
    case closed
    /// It is, with why the last name tried won't do, if it didn't.
    case open(problem: InvalidPainName?)
}

extension PainKind {
    /// The name the person gave another kind of pain, or nil for a kind of the app's.
    var otherName: String? {
        guard case .other(let name) = self else { return nil }
        return name.description
    }
}

// Home says the same of a name for another kind, in its own words: a few lines repeated rather than
// a module both screens would depend on for them.
extension InvalidPainName {
    /// What the page says of a name that won't do.
    fileprivate var words: String {
        switch self {
        case .empty: "Type a name first."
        case .tooLong: "That name is too long. Try a shorter one."
        }
    }
}
