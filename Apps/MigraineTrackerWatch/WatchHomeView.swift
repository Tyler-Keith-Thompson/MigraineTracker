import DependencyInjection
import SwiftUI
import WatchTransfer

// It lives in the app rather than a feature module because scripts/modules.py builds feature
// modules for iOS alone (IOS_MODULES); move it into a module once the watch has more than one screen.
// It stays thin: what each tap and each state leads to is MigraineSender's (WatchTransfer), where the
// Mac tests reach it.

/// The watch's one screen: the app's name over the pressure, which shows as a placeholder until the
/// watch reads one, and the button that logs a migraine, with Undo for ten seconds after. A migraine
/// goes to the iPhone once Undo's time runs out, never before.
struct WatchHomeView: View {
    @ConstructorInjected(Container.migraineSender) private var sender: MigraineSender
    @State private var logState = WatchLogState.ready
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title3) private var logButtonHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .title3) private var undoButtonHeight: CGFloat = 48
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text("Headfront")
                    .font(.watchTitle)
                    .foregroundStyle(.secondary)
                Text("--")
                    .font(.watchFigure)
                    .foregroundStyle(.primary)
                    .accessibilityValue("Pressure not read yet")
                    .minimumScaleFactor(0.5)
                logButton
                logAnswer
            }
            .multilineTextAlignment(.center)
        }
        // watchOS draws every app dark; this keeps previews and any future light context the same.
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : .smooth, value: logState)
        // Started by a tap through the state, as the iPhone's home screen does: a new state ends the
        // last one's work, so Undo's time stops when it is tapped. Saves and removals run to the end
        // whatever happens to this task.
        .task(id: logState) {
            let started = logState
            guard let next = await sender.next(after: started), !Task.isCancelled else { return }
            // A tap can change the state after the work ends and before SwiftUI cancels this task,
            // so the work ends only the state it was started for, never a newer one.
            logState.compareExchange(expected: started, desired: next)
        }
    }

    private var logButton: some View {
        Button {
            logState = sender.log(after: logState)
        } label: {
            Text("I have a migraine")
                .font(.watchAction)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: logButtonHeight)
        }
        .buttonStyle(.borderedProminent)
        .tint(.watchAction)
        .disabled(logState.isBusy)
        .accessibilityLabel("I have a migraine")
        .accessibilityHint("Logs a migraine starting now, and sends it to your iPhone.")
        .accessibilityIdentifier("logMigraine")
    }

    @ViewBuilder private var logAnswer: some View {
        if let words = words(for: logState) {
            Text(words)
                .font(.watchWords)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("migraineLog")
        }
        if let entry = logState.undoable {
            Button {
                logState = .removing(entry)
            } label: {
                Text("Undo")
                    .font(.watchAction)
                    .frame(maxWidth: .infinity, minHeight: undoButtonHeight)
            }
            .buttonStyle(.bordered)
            .disabled(logState.isBusy)
            .accessibilityLabel("Undo the migraine just logged")
            .accessibilityIdentifier("undoMigraine")
        }
    }

    /// What the screen says under the button in `logState`, or nil when it says nothing.
    private func words(for logState: WatchLogState) -> String? {
        switch logState {
        case .ready, .saving:
            nil
        case .logged(let entry), .kept(let entry), .removing(let entry):
            "Migraine logged at \(entry.start.formatted(date: .omitted, time: .shortened))"
        case .failed:
            "Your migraine wasn't saved. Tap the button to try again."
        case .removed:
            "Migraine removed"
        case .notRemoved:
            "Your migraine wasn't removed. You can delete it in History on your iPhone."
        }
    }
}

// DesignSystem's type and action color, copied: that module imports UIKit and is in IOS_MODULES, so
// it builds for iOS alone. A few lines duplicated cost less than a watch build of it for now.
extension Font {
    /// The app's name, as DesignSystem's `title2Bold`: scaled with Dynamic Type from the title 2 style.
    fileprivate static let watchTitle = Font.system(.title2, design: .rounded, weight: .bold)
    /// The pressure, as DesignSystem's `largeTitleBold`: scaled with Dynamic Type from the large
    /// title style, the largest that fits a watch's screen.
    fileprivate static let watchFigure = Font.system(.largeTitle, design: .rounded, weight: .bold)
    /// A button's label, as DesignSystem's `titleBold` one step smaller for the watch's width.
    fileprivate static let watchAction = Font.system(.title3, design: .rounded, weight: .bold)
    /// What the screen says after a tap: scaled with Dynamic Type from the headline style.
    fileprivate static let watchWords = Font.system(.headline, design: .rounded)
}

extension Color {
    /// The log button's fill, DesignSystem's `actionPrimary` in dark mode, which the watch always is.
    fileprivate static let watchAction = Color(red: 0x1F / 255, green: 0x6F / 255, blue: 0xDB / 255)
}
