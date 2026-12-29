#if os(iOS) || os(watchOS)
import SwiftUI
import WatchSiriIntents
import WidgetKit

/// The log widget's face: one button as large as the face, what was logged in its place, or where to log.
struct LogPainView: View {
    /// What the face shows.
    let face: LogPainFace
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        VStack(spacing: WidgetSpacing.withinItem) {
            if let note = face.note {
                Text(note)
                    .font(.widgetNote)
                    .foregroundStyle(Color.widgetSignal)
                    .lineLimit(2)
            }
            switch face {
            case .button:
                Button(intent: LogMainPainIntent()) { filled(title, with: buttonFill, words: .white) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityHint("Logs it, starting now, and sends it to your iPhone.")
            case .logged:
                filled(Text("\(Image(systemName: "checkmark")) \(title)"), with: .widgetFront.opacity(0.18), words: .widgetFront)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(title)
            case .unreadable:
                filled(title, with: .widgetFront.opacity(0.18), words: .widgetFront)
            }
        }
        .minimumScaleFactor(0.5)
        // As the pressure's face: its size is fixed, and VoiceOver reads all of it at any size.
        .dynamicTypeSize(...DynamicTypeSize.largestFace)
    }

    private var title: String {
        face.title(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    // A tinted face draws every color as the tint, only its opacity kept, which would hide the words in the
    // fill.
    private var buttonFill: Color {
        renderingMode == .fullColor ? .widgetAction : .white.opacity(0.25)
    }

    private func filled(_ words: String, with fill: Color, words color: Color) -> some View {
        filled(Text(words), with: fill, words: color)
    }

    /// `words` over a rounded `fill` as large as the face leaves it.
    private func filled(_ words: Text, with fill: Color, words color: Color) -> some View {
        words
            .font(.widgetAction)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .foregroundStyle(color)
            .padding(.horizontal, WidgetSpacing.withinItem * 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill, in: RoundedRectangle(cornerRadius: 14.5))
            .contentShape(RoundedRectangle(cornerRadius: 14.5))
    }
}
#endif
