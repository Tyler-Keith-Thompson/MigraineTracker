import Clocks
import DesignSystem
import MigraineLog
import PressureUnits
import SwiftUI

// Apart from HomeView, which holds the screen's state and its work, so each stays a size a reader
// takes in: this is what scrolls, laid out from the state it is given. The size class is
// given too rather than read here: ViewInspector builds a child view outside SwiftUI, where
// an @Environment property may read the simulator's own values (see PressureSection).
/// What scrolls on the home screen: the panels, the pressure, the risk and the details, one column
/// in a compact width, or in a regular one the pressure over the day's curve and the risk and the
/// details in cards (`RegularHome`).
struct HomeContent<Panels: View, OtherKindButton: View>: View {
    /// How the words are written.
    struct Words {
        /// The language and region the numbers and the words are written for.
        let locale: Locale
        /// The calendar the times are read in.
        let calendar: Calendar
        /// The time zone the times are shown in.
        let timeZone: TimeZone
        /// What the words call this device, "iPhone" or "iPad".
        let deviceName: String
    }

    /// What the screen shows of the pressure.
    let state: HomeView.ViewState
    /// What the screen keeps between appearances: the risks, the forecast, whether the details show.
    let model: HomeModel
    /// The person's main kind of pain.
    let mainKind: PainKind
    /// The unit the pressure is shown in.
    let unit: PressureUnit
    /// How the words are written.
    let words: Words
    /// The clock the forecast's day ahead is measured by.
    let clock: WallClock
    /// Where a dismissal of the notification offer is kept.
    let dismissal: NotificationOfferDismissal
    /// Whether the width is regular.
    let isRegular: Bool
    /// Whether the button that logs another kind is here rather than pinned.
    let showsOtherKindButton: Bool
    /// Whether the chart of all the weather takes the place of the day's line.
    let showsAllWeather: Bool
    /// The room above the pinned buttons, inside the margins.
    let room: HomeRoom
    /// The panels over the pressure.
    @ViewBuilder let panels: Panels
    /// The button that logs another kind, at the end of what scrolls while it isn't pinned (`PinnedCompanion`).
    @ViewBuilder let otherKindButton: OtherKindButton
    // The gaps between sections grow with the text; the side margin stays fixed (Spacing.margin).
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    @ScaledSpacing(.betweenGroups) private var shortSectionSpacing

    var body: some View {
        Group {
            if isRegular {
                regular
            } else {
                VStack(alignment: .leading, spacing: columnSpacing) {
                    panels
                    VStack(alignment: .leading, spacing: columnSpacing) {
                        content(drawingCurve: true)
                        riskView(inFull: false)
                        // As wide as the screen, so the card under it is too.
                        details(.disclosure)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if showsOtherKindButton {
                        otherKindButton
                    }
                }
            }
        }
    }

    /// The gap between the sections of the one column, closed up on a short screen.
    private var columnSpacing: CGFloat {
        room.isShort ? shortSectionSpacing : sectionSpacing
    }

    private var regular: some View {
        RegularHome(height: room.height) {
            panels
        } pressure: {
            content(drawingCurve: false)
        } risk: {
            if let risk = riskView(inFull: true) {
                Card { risk.frame(maxHeight: .infinity, alignment: .top) }
                    .accessibilityIdentifier("homeRiskCard")
            }
        } details: {
            details(.open)
        } footer: {
            if showsOtherKindButton {
                otherKindButton
            }
        } curve: {
            if let chart = allWeather(.filling) {
                chart
            } else {
                curve
            }
        }
    }

    private func riskView(inFull: Bool) -> MigraineRiskView? {
        model.risk.view(mainKind: mainKind, unit: unit, locale: words.locale, dismissal: dismissal, inFull: inFull)
    }

    private func details(_ presentation: HomeDetails.Presentation) -> HomeDetails {
        HomeDetails(
            model: model,
            state: state,
            mainKind: mainKind,
            unit: unit,
            locale: words.locale,
            deviceName: words.deviceName,
            presentation: presentation
        )
    }

    /// The chart of all the weather at `height`, or `nil` while the person doesn't try it here or it has
    /// nothing to draw.
    private func allWeather(_ height: HomeWeatherChart.Height) -> HomeWeatherChart? {
        guard showsAllWeather, state.weather != nil, let day = model.allWeather else { return nil }
        return HomeWeatherChart(
            day: day,
            model: model,
            unit: unit,
            locale: words.locale,
            calendar: words.calendar,
            timeZone: words.timeZone,
            deviceName: words.deviceName,
            height: height
        )
    }

    // Not while the chart of all the weather is read, which would show the line for a moment before it;
    // the line again when the day can't be read or holds no weather, as it is drawn from readings the
    // screen already has.
    /// The weather's day as a line, or `nil` while the screen shows no weather reading or too few, or
    /// the chart of all the weather in its place.
    private var sparkline: PressureSparkline? {
        guard !showsAllWeather || model.weather.hasNoDay else { return nil }
        guard case .reading(let shown, _, let weather) = state, let latest = shown.weather else { return nil }
        return PressureSparkline(weather: weather, latest: latest, forecast: model.forecast.readings(at: latest))
    }

    /// The day's large curve of a regular width, with its words, or `nil` while there is no line.
    private var curve: PressureCurve? {
        sparkline.map { sparkline in
            let outlook = state.weather.flatMap { model.forecast.dayAhead(from: $0, clock: clock) }?.outlook
            let labels = PressureCurveLabels(
                sparkline,
                outlook: outlook,
                in: unit,
                locale: words.locale,
                calendar: words.calendar,
                timeZone: words.timeZone
            )
            return PressureCurve(sparkline: sparkline, labels: labels)
        }
    }

    // In a regular width the day is drawn large under the trend (`regular`'s curve) instead.
    @ViewBuilder private func content(drawingCurve: Bool) -> some View {
        switch state {
        case .waiting:
            PressureMessage(title: "Reading the air pressure", detail: "It shows here in a moment.")
        case .reading(let shown, let tendency, _):
            PressureSection(
                shown: shown,
                tendency: PressureTendencyLabel(tendency, in: unit, locale: words.locale),
                outlook: shown.weather.flatMap { model.forecast.dayAhead(from: $0, clock: clock) }.map { ahead in
                    PressureOutlookLabel(
                        ahead.outlook,
                        now: ahead.now,
                        in: unit,
                        locale: words.locale,
                        calendar: words.calendar,
                        timeZone: words.timeZone
                    )
                },
                sparkline: drawingCurve ? sparkline?.shallow(room.isShort) : nil,
                allWeather: drawingCurve ? allWeather(room.isShort ? .short : .standard) : nil,
                unit: unit,
                locale: words.locale,
                calendar: words.calendar,
                timeZone: words.timeZone,
                deviceName: words.deviceName
            )
        case .waitingForWeather:
            PressureMessage(title: "Waiting for the weather", detail: "The pressure from the weather service shows here shortly.")
        case .notAuthorized:
            MotionAccessMessage(spacing: sectionSpacing)
        }
    }
}
