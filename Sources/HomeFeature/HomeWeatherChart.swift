import AllWeatherChart
import DesignSystem
import MigraineLog
import PressureTimelineModule
import PressureUnits
import SwiftUI

// History's chart of all the weather (AllWeatherChart), low and with a key of symbols and short values, so
// the screen still fits an iPhone. No title or caption, as the figure over it says where and when, and no
// callout or "Add a migraine here", as the button that logs one is on the screen. The pressure stays in the
// key though the figure has it: it says which line is the pressure's, and has its value while a finger is
// on the chart.
/// Home's chart of all the weather: the last day and the forecast's next in one plot, over a key of each
/// series' symbol and value, a tap on which brings that series forward. A finger on the plot shows the
/// moment under it, with its values in the key, until it lifts; VoiceOver reads the plot as one element
/// that steps through the moments.
struct HomeWeatherChart: View {
    /// How tall the plot is.
    enum Height {
        /// On a phone held upright.
        case standard
        /// On a short one, such as an iPhone SE.
        case short
        /// What it is offered, in a regular width.
        case filling
    }

    /// The day it draws.
    let day: HomeWeatherDay
    /// The model that keeps the moment selected and the series brought forward.
    let model: HomeModel
    let unit: PressureUnit
    // Given rather than read from the environment, as PressureSection's are.
    let locale: Locale
    let calendar: Calendar
    let timeZone: TimeZone
    let deviceName: String
    let height: Height
    @ScaledSpacing(.withinItem) private var spacing
    // The plot with the times under it, scaled with the largest style, which grows least, as History's is.
    @ScaledMetric(relativeTo: .largeTitle) private var standardHeight: CGFloat = 122
    @ScaledMetric(relativeTo: .largeTitle) private var shortHeight: CGFloat = 84
    @ScaledMetric(relativeTo: .largeTitle) private var symbolColumn = OverlaidChart.symbolColumn
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let words = words
        VStack(alignment: .leading, spacing: spacing) {
            chart(words)
            if dynamicTypeSize.isAccessibilitySize {
                // In the ends' place, as the plot is narrower than the time at these sizes.
                ZStack(alignment: .leading) {
                    TimelineEnds(span: words.drawing.span)
                        .opacity(words.selected == nil ? 1 : 0)
                    momentTime(words)
                }
            }
            HomeWeatherKey(entries: words.compactEntries, forward: forward)
        }
        // Filling the room, the key's symbols would end on the scroll view's edge, which cuts them.
        .padding(height == .filling ? .bottom : [], .withinItem)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(trigger: model.weather.scrub.pulse) { _, new in
            new.feedback.map(\.sensoryFeedback)
        }
    }

    /// What the chart draws and says, at the moment selected or the newest.
    private var words: AllWeatherWords {
        let entries = day.day.entries
        let logHoldsOtherKinds = entries?.contains { $0.kind.category != PainKind.migraine.category } ?? false
        let inputs = AllWeatherDrawing.Inputs(
            charts: day.charts, health: model.weather.health, firstEntry: nil, locale: locale, calendar: calendar, timeZone: timeZone
        )
        return AllWeatherWords(
            drawing: model.weather.drawings.output(of: inputs, AllWeatherDrawing.init),
            marks: PainMarks(entries: entries, isShown: true, filter: .all, logHoldsOtherKinds: logHoldsOtherKinds),
            formatter: MomentFormatter(
                unit: unit,
                entries: entries,
                locale: locale,
                calendar: calendar,
                timeZone: timeZone,
                barometerIsOnThisDevice: day.day.barometerIsOnThisDevice,
                deviceName: deviceName,
                filter: .all,
                logHoldsOtherKinds: logHoldsOtherKinds
            ),
            selected: model.weather.scrub.moment(in: day.moments)
        )
    }

    private func chart(_ words: AllWeatherWords) -> some View {
        OverlaidChart(
            words,
            over: .day,
            forward: model.weather.forward,
            // On a plot this low a high's figure stands on the words over the chart and a low's on the sleep,
            // and on an iPad's taller one the high's would share its corner with the moment's time.
            writesExtremes: false,
            scrub: scrub,
            selection: selection,
            action: words.selected == nil ? nil : OverlaidChart.Action(name: "Back to now") { scrub(.clear) },
            fillsHeight: true
        )
        .frame(height: plotHeight)
        .overlay(alignment: isLate(words) ? .topLeading : .topTrailing) {
            if !dynamicTypeSize.isAccessibilitySize {
                momentTime(words)
                    .padding(.horizontal, .withinItem)
                    // Its own ground, so the lines behind it don't run through the words, and low enough
                    // to cover the whole of the word "Forecast", which starts lower than it.
                    .padding(.bottom, .withinItem)
                    .background(Color.surface)
                    .padding(.trailing, isLate(words) ? 0 : symbolColumn)
            }
        }
        .roomForPainSymbols(of: words.marks)
    }

    /// When the moment selected is, or nothing while none is.
    @ViewBuilder private func momentTime(_ words: AllWeatherWords) -> some View {
        if let selected = words.selected {
            Text(words.formatter.compactTime(of: selected))
                .font(.footnoteRegular.monospacedDigit())
                .foregroundStyle(Color.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .accessibilityIdentifier("momentTime")
        }
    }

    /// Whether the moment selected is in the plot's later half, when its time stands over the earlier one.
    private func isLate(_ words: AllWeatherWords) -> Bool {
        guard let start = words.selected?.interval.start else { return false }
        let domain = words.drawing.plot.domain
        return start.timeIntervalSince(domain.lowerBound) > domain.upperBound.timeIntervalSince(domain.lowerBound) / 2
    }

    private var plotHeight: CGFloat? {
        switch height {
        case .standard: standardHeight
        case .short: shortHeight
        case .filling: nil
        }
    }

    /// Moves the moment selected, over the day the model holds whenever it is asked.
    func scrub(_ action: TimelineScrub.Action) {
        guard let moments = model.allWeather?.moments else { return }
        model.weather.scrub(action, over: moments)
    }

    /// The series brought forward, which the key's tiles pick.
    private var forward: Binding<Set<OverlaidSeries>> {
        Binding { [model] in
            model.weather.forward
        } set: { [model] series in
            model.weather.forward = series
        }
    }

    // Lifting the finger goes back to now rather than holding the moment, as nothing on this screen is
    // done with one. Read from the model when asked, as the chart keeps the binding it was first given.
    private var selection: Binding<Date?> {
        Binding { [model] in
            model.weather.scrub.selected
        } set: { date in
            scrub(date.map(TimelineScrub.Action.drag) ?? .clear)
        }
    }
}
