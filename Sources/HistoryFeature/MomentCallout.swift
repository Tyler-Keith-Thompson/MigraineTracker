import BarometerService
import DesignSystem
import MigraineLog
import PressureTimelineModule
import SwiftUI

// Over the chart, at the top of its plot on the half away from the finger (CalloutPlacement),
// rather than a card in the screen's column: a card that opened as the finger lifted pushed the
// chart and everything under it down. The callout is drawn over the chart, so nothing around it
// moves, whether it shows, grows or goes.
/// The callout of the moment selected on the history screen's chart: when it was, the chart's own
/// value there (a pressure with its change over the three hours before), and the entries the filter
/// shows that started in it (once the log holds a kind other than a migraine, a line a kind after
/// its symbol in its color). In a moment still to come each weather value is the forecast's.
///
/// While a finger scrubs, that is all it shows. Once the moment is held, it adds × to clear the
/// selection, "All readings", which opens every other series' value at the moment inside the
/// callout, and "Add a migraine here", which adds one at once (never at a moment still to come), or,
/// where the start it adds at isn't the moment's, names it: "Add a migraine at 8:00 PM". Compact,
/// over a plot too narrow for it at full width or at the accessibility text sizes, it leaves out the
/// time and the value, which the chart's header shows over it, keeping a pressure's change beside ×. Only its
/// buttons take a touch: a tap or a drag anywhere else on it reaches the chart under it, so the
/// moment moves.
///
/// Under the bands of all the weather it is compact too and has no "All readings", as the header and
/// each band's label say the moment's time and values.
///
/// Its buttons are VoiceOver's, Voice Control's and Full Keyboard Access's to reach: "Clear", "All
/// readings" with whether they're shown, and the add, by its words. Its words are hidden from
/// VoiceOver, which hears the moment as the chart's value.
struct MomentCallout: View {
    /// The moment selected.
    let moment: PressureMoment
    /// The chart the callout stands over, whose value it shows first.
    let series: HistorySeries
    /// The sources "All readings" names, in order.
    let sources: [PressureSource]
    /// The conditions "All readings" names after the sources, in order.
    let conditions: [ConditionTimeline.Condition]
    /// How the moment is written.
    let formatter: MomentFormatter
    /// Whether the finger has lifted, or VoiceOver stepped, leaving the moment held; false while a
    /// finger scrubs.
    let isHeld: Bool
    /// Adds a migraine at the moment, or nil while none can be added: a migraine
    /// is being saved or removed.
    let addMigraine: (() -> Void)?
    /// What the button that adds says: "Add a migraine here", or the start it logs when that isn't the
    /// moment's start, "Add a migraine at 8:00 PM".
    let addWords: String
    /// Whether "All readings" is open, showing every other series' value at the moment.
    @Binding var showsAll: Bool
    /// Clears the selection.
    let clear: () -> Void
    /// Whether it leaves out the time and the chart's value, which the chart's header shows, as it
    /// does at the accessibility text sizes whatever this says.
    private(set) var isCompact = false
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        VStack(alignment: .leading, spacing: lineSpacing) {
            // The chart's header over it says the time and the value, so where the callout is narrow
            // it keeps to what only it says, and stays shorter than the chart.
            if keepsToWhatStarted && change == nil && !putsClearOverWords {
                // A condition's chart has no change to head the callout, so what started then
                // takes the line beside × rather than leaving it empty. × stands on the line's
                // baseline and takes no height of its own: its 44-point target, taller than a
                // footnote's line, would otherwise leave a band under the words.
                HStack(alignment: .firstTextBaseline, spacing: lineSpacing) {
                    started
                    Spacer(minLength: 0)
                    if isHeld {
                        clearButton
                            .frame(height: 0)
                    }
                }
                // Over "All readings" under it, whose target the overflowing × reaches into.
                .zIndex(1)
            } else if keepsToWhatStarted {
                compactHeading
                started
            } else {
                heading
                shownValue
                started
            }
            if isHeld {
                // Opened on another chart, it stays open for that one; here every value is over it, and
                // no button would close it.
                if showsAll, series != .allWeather {
                    others
                }
                // "All readings" and adding a migraine on one line while they fit, so the callout
                // stays short; one over the other where they don't.
                RowOrColumnLayout(spacing: rowSpacing, columnSpacing: 0) {
                    if series != .allWeather {
                        allReadings
                    }
                    addButton
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.betweenItems)
        .background(shape.fill(Color.raised).passingThrough())
        // A hairline in both modes: it floats over the chart's gridlines and fill, which the raised
        // color alone doesn't part it from in light mode.
        .overlay { shape.strokeBorder(Color.hairline, lineWidth: 1).passingThrough() }
        // Its buttons alone, so each is reached on its own; the words are the chart's value's.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("momentCallout")
    }

    /// Whether it leaves out the time and the chart's value, which are read off what is over it.
    private var keepsToWhatStarted: Bool {
        isCompact || dynamicTypeSize.isAccessibilitySize || series == .allWeather
    }

    // Under all the weather's bands the callout may be as tall as it needs, while over a chart a row
    // for × alone would cover more of the line.
    /// Whether × takes a row over the words at the accessibility sizes, where beside them it breaks
    /// them mid-word.
    private var putsClearOverWords: Bool {
        dynamicTypeSize.isAccessibilitySize && series == .allWeather
    }

    // The time beside ×, which takes the corner a dismissal is looked for in, the time wrapping
    // beside it where the two don't fit on a line rather than × adding a row of its own.
    private var heading: some View {
        HStack(alignment: .center, spacing: lineSpacing) {
            Text(formatter.compactTime(of: moment))
                .font(.footnoteRegular.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .passingThrough()
                .accessibilityIdentifier("momentTime")
            if isHeld {
                clearButton
            }
        }
    }

    // A pressure's change, which the header doesn't say, beside ×; × alone at the trailing edge for
    // a condition, and nothing while a finger scrubs a condition's chart.
    @ViewBuilder private var compactHeading: some View {
        let change = change
        if change != nil || isHeld {
            HStack(alignment: .center, spacing: lineSpacing) {
                if let change {
                    // One line, shrinking a little rather than wrapping "in 3 h" under it, on a
                    // phone's callout, where it is a few points wider than the room beside ×;
                    // wrapping at the accessibility sizes, where shrinking would undo the size.
                    Text(change)
                        .font(.footnoteRegular.monospacedDigit())
                        .foregroundStyle(Color.inkMuted)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.8)
                        .fixedSize(horizontal: false, vertical: true)
                        .passingThrough()
                        .accessibilityIdentifier("momentChange")
                }
                Spacer(minLength: 0)
                if isHeld {
                    clearButton
                }
            }
        }
    }

    /// The moment's pressure change over 3 hours on a pressure's chart, or nil on any other.
    private var change: String? {
        switch series {
        case .pressure, .barometer:
            reading(of: series == .pressure ? .weather : .barometer).map(formatter.compactChange(of:)) ?? "— in 3 h"
        case .allWeather, .temperature, .humidity, .airQuality:
            nil
        }
    }

    /// This callout, leaving out the time and the chart's value when `isCompact`.
    func compact(_ isCompact: Bool) -> MomentCallout {
        var callout = self
        callout.isCompact = isCompact
        return callout
    }

    private var clearButton: some View {
        Button(action: clear) {
            Image(systemName: "xmark")
        }
        .buttonStyle(.icon)
        .accessibilityLabel("Clear")
        .accessibilityHint("Takes the selection off the chart")
        .accessibilityIdentifier("clearMoment")
    }

    /// The chart's own value at the moment, a pressure's change beside it, or under it where the two
    /// don't fit on one line.
    private var shownValue: some View {
        value.passingThrough()
    }

    @ViewBuilder private var value: some View {
        switch series {
        case .allWeather:
            // Each band's label says its own.
            EmptyView()
        case .pressure, .barometer:
            let reading = reading(of: series == .pressure ? .weather : .barometer)
            RowOrColumnLayout(spacing: rowSpacing) {
                Text(reading.map(formatter.pressure(of:)) ?? "No reading")
                    .font(.bodyEmphasized.monospacedDigit())
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(reading.map(formatter.compactChange(of:)) ?? "— in 3 h")
                    .font(.footnoteRegular.monospacedDigit())
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .temperature, .humidity, .airQuality:
            let reading = moment.conditions.first { series.charts($0.condition) }.flatMap { moment.shownReading(of: $0.condition) }
            Text(reading.map(formatter.value(of:)) ?? "No reading")
                .font(.bodyEmphasized.monospacedDigit())
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // Once the log holds another kind, a line a kind, each after its symbol in its kind's color, as
    // the list and the key show it, the words in the text's own shade, which every marker color
    // can't match for contrast. A log of migraines alone keeps its one line in the migraines' red.
    /// The entries that started in the moment.
    @ViewBuilder private var started: some View {
        let lines = formatter.logHoldsOtherKinds ? formatter.startedLines(of: moment) : []
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: lineSpacing) {
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: lineSpacing) {
                        PainMarkSymbol(style: PainMarkStyle(line.kind.category))
                        Text(line.words)
                            .font(.footnoteRegular)
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .passingThrough()
            .accessibilityIdentifier("momentStarted")
        } else {
            Text(formatter.migraines(of: moment))
                .font(.footnoteRegular)
                .foregroundStyle(moment.migraines.isEmpty ? Color.inkMuted : Color.signal)
                .fixedSize(horizontal: false, vertical: true)
                .passingThrough()
        }
    }

    private var allReadings: some View {
        Button {
            showsAll.toggle()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: lineSpacing) {
                Text("All readings")
                Image(systemName: showsAll ? "chevron.up" : "chevron.down")
                    .accessibilityHidden(true)
            }
            // The callout's own size, smaller than a screen's text buttons.
            .font(.footnoteRegular.weight(.semibold))
        }
        .buttonStyle(.leadingText)
        .accessibilityLabel("All readings")
        .accessibilityValue(showsAll ? "Shown" : "Hidden")
        .accessibilityIdentifier("allReadings")
    }

    /// Every other series' value at the moment, a row each, a pressure's change under its row.
    private var others: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            ForEach(sources.filter { !series.charts($0) }, id: \.self) { source in
                let reading = reading(of: source)
                VStack(alignment: .leading, spacing: lineSpacing) {
                    line(
                        name: source.calloutTitle(barometerIsOnThisDevice: formatter.barometerIsOnThisDevice, deviceName: formatter.deviceName),
                        value: reading.map(formatter.pressure(of:)) ?? "No reading"
                    )
                    Text(reading.map(formatter.compactChange(of:)) ?? "— in 3 h")
                        .font(.footnoteRegular.monospacedDigit())
                        .foregroundStyle(Color.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(conditions.filter { !series.charts($0) }, id: \.self) { condition in
                line(name: condition.title, value: moment.shownReading(of: condition).map(formatter.value(of:)) ?? "No reading")
            }
        }
        .passingThrough()
        .accessibilityIdentifier("allReadingsList")
    }

    // The name and its value on one line, the value at the trailing edge where figures line up; one
    // over the other at the accessibility sizes, where one line can't hold both.
    private func line(name: String, value: String) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: lineSpacing))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: rowSpacing))
        return layout {
            Text(name)
                .font(.footnoteRegular)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
            Text(value)
                .font(.footnoteRegular.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // Words alone rather than a capsule, in the callout's own size, so the callout stays small; a tap
    // adds the migraine at once, and the callout that says so takes this one's place. Off rather
    // than gone while it can't add, so the callout doesn't change shape while a migraine is saved.
    // Gone at a moment still to come, where a migraine can't have started.
    @ViewBuilder private var addButton: some View {
        if !moment.isForecast {
            Button {
                addMigraine?()
            } label: {
                Text(addWords)
                    .font(.footnoteRegular.weight(.semibold))
            }
            .buttonStyle(.leadingText)
            .disabled(addMigraine == nil)
            .accessibilityLabel(addWords)
            .accessibilityHint("Adds a migraine starting at the time selected")
            .accessibilityIdentifier("addMigraine")
        }
    }

    // A moment still to come holds the forecast's pressure, not the weather's, so the weather's value
    // is the forecast's, written as the forecast's.
    /// The reading of `source` the callout shows: its own, or for the weather in a moment still to
    /// come, the forecast's.
    private func reading(of source: PressureSource) -> PressureMoment.Reading? {
        let shown = source == .weather && moment.isForecast ? PressureSource.forecast : source
        return moment.readings.first { $0.source == shown }
    }
}

// Hidden from VoiceOver as well as from touches: the chart's value already says the moment in full,
// every series' reading and what started in it, so the callout's words would be heard twice.
// Rejected: the callout as one element labelled with the moment (its buttons then reached only as
// custom actions, which Voice Control and Full Keyboard Access don't offer), and turning off hit
// testing on the whole callout (its buttons with it).
extension View {
    /// This part of the callout with touches passing through it to the chart under it, and hidden
    /// from VoiceOver, which hears the moment as the chart's value.
    fileprivate func passingThrough() -> some View {
        allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension HistorySeries {
    /// Whether the series' chart draws `source`: the pressure and all the weather the weather's, the
    /// barometer its own.
    fileprivate func charts(_ source: PressureSource) -> Bool {
        switch (self, source) {
        case (.allWeather, .weather), (.pressure, .weather), (.barometer, .barometer): true
        default: false
        }
    }

    /// Whether the series' chart draws `condition`.
    fileprivate func charts(_ condition: ConditionTimeline.Condition) -> Bool {
        switch (self, condition) {
        case (.allWeather, _), (.temperature, .temperature), (.humidity, .relativeHumidity), (.airQuality, .usAirQualityIndex): true
        default: false
        }
    }
}
