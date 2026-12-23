import BarometerService
import DesignSystem
import MigraineLog
import PressureTimelineModule
import SwiftUI

/// What the history screen's charts show at the moment held on them, once the finger lifts or
/// VoiceOver steps to it: when it was, each source's pressure there and its change over the three
/// hours before, the weather's temperature and humidity there, the US Air Quality Index there with
/// its EPA category, the entries the filter shows that started in it (once the log holds a kind
/// other than a migraine, a line a kind after its symbol in its color), a button that adds a
/// migraine there and one that clears the selection (in a moment still to come, the forecast's
/// pressure, written as the forecast's, and no button to add a migraine).
///
/// Each row is a name with its value at the trailing edge, a pressure's change under it, so the
/// card stays short enough to leave the chart under it on a phone's screen; at the accessibility
/// sizes each value goes under its name.
struct MomentReadout: View {
    /// The moment held.
    let moment: PressureMoment
    /// The sources the rows name, in order.
    let sources: [PressureSource]
    /// The conditions the rows under the sources' name, in order.
    let conditions: [ConditionTimeline.Condition]
    /// How the moment is written.
    let formatter: MomentFormatter
    /// Asks when a migraine added at the moment started, or nil while none can be added: a
    /// migraine is being saved or removed.
    let addMigraine: (() -> Void)?
    /// Clears the selection.
    let clear: () -> Void
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @ScaledSpacing(.withinItem) private var symbolSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // A card: the moment's figures are one unit, read together, apart from the chart under them.
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: rowSpacing) {
                Text(formatter.time(of: moment))
                    .font(.bodyEmphasized)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(sources, id: \.self) { source in
                    row(source, reading: reading(of: source))
                }
                ForEach(conditions, id: \.self) { condition in
                    row(condition, reading: moment.conditions.first { $0.condition == condition })
                }
                started
                actions
            }
        }
        // VoiceOver reads the moment through the chart's value as it steps, so the rows here read
        // the same words in their own order for a person who swipes past the chart.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("momentReadout")
    }

    // Once the log holds another kind, a line a kind, each after its symbol in its kind's color, as
    // the list and the key show it, the words in the text's own shade, which every marker color
    // can't match for contrast; VoiceOver reads them as the one sentence the charts say. A log of
    // migraines alone keeps its one line in the migraines' red.
    /// The entries that started in the moment.
    @ViewBuilder private var started: some View {
        let lines = formatter.logHoldsOtherKinds ? formatter.startedLines(of: moment) : []
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: lineSpacing) {
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: symbolSpacing) {
                        PainMarkSymbol(style: PainMarkStyle(line.kind.category))
                        Text(line.words)
                            .font(.bodyRegular)
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(formatter.migraines(of: moment))
            .accessibilityIdentifier("momentStarted")
        } else {
            Text(formatter.migraines(of: moment))
                .font(.bodyRegular)
                .foregroundStyle(moment.migraines.isEmpty ? Color.ink : Color.signal)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // A moment in the forecast holds the forecast's pressure, not the weather's, so the weather's row
    // shows it, written as the forecast's.
    /// What `source`'s row shows of the moment: its reading, or for the weather in a moment in the
    /// forecast, the forecast's.
    private func reading(of source: PressureSource) -> PressureMoment.Reading? {
        let shown = source == .weather && moment.isForecast ? PressureSource.forecast : source
        return moment.readings.first { $0.source == shown }
    }

    private func row(_ source: PressureSource, reading: PressureMoment.Reading?) -> some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            line(
                name: source.readoutTitle(barometerIsOnThisDevice: formatter.barometerIsOnThisDevice, deviceName: formatter.deviceName),
                value: reading.map(formatter.pressure(of:)) ?? "No reading"
            )
            Text(reading.map(formatter.change(of:)) ?? "Change over 3 hours: —")
                .font(.footnoteRegular.monospacedDigit())
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ condition: ConditionTimeline.Condition, reading: PressureMoment.ConditionReading?) -> some View {
        line(name: condition.title, value: reading.map(formatter.value(of:)) ?? "No reading")
            .accessibilityElement(children: .combine)
    }

    // The name and its value on one line, the value at the trailing edge where figures line up
    // down the card; one over the other at the accessibility sizes, where one line can't hold both.
    private func line(name: String, value: String) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: lineSpacing))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: rowSpacing))
        return layout {
            Text(name)
                .font(.bodyRegular)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
            Text(value)
                .font(.bodyEmphasized.monospacedDigit())
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // Beside each other, as a pair of the card's own actions; one over the other at the
    // accessibility sizes.
    private var actions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: rowSpacing))
        return layout {
            addButton
            clearButton
        }
    }

    // Outlined rather than filled: the panel it opens holds the filled "Add the migraine", the one
    // action the screen fills. Off rather than gone while it can't add, so the card doesn't change
    // shape while a migraine is saved. Gone at a moment still to come, where a migraine can't have
    // started.
    @ViewBuilder private var addButton: some View {
        if !moment.isForecast {
            Button {
                addMigraine?()
            } label: {
                Text("Add a migraine here")
            }
            .buttonStyle(.compact)
            .disabled(addMigraine == nil)
            .accessibilityLabel("Add a migraine here")
            .accessibilityHint("Asks when the migraine started, starting at the time selected")
            .accessibilityIdentifier("addMigraine")
        }
    }

    private var clearButton: some View {
        Button(action: clear) {
            Text("Clear the time")
        }
        .buttonStyle(.text)
        .accessibilityLabel("Clear the time")
        .accessibilityHint("Takes the selection off the chart")
        .accessibilityIdentifier("clearMoment")
    }
}
