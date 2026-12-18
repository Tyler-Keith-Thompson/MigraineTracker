import DependencyInjection
import DesignSystem
import OnboardingFeature
import PressureUnits
import SwiftUI

/// The settings screen: the unit every pressure in the app shows in and the unit every temperature
/// shows in, each picked from two large rows, and two large buttons, one that shows the onboarding
/// again and one that lists the studies it cites.
///
/// The row for each of the person's units is marked with a checkmark, a fill and VoiceOver's
/// "selected". Tapping the other row picks it, and the pick is kept for later launches. Until the
/// person picks a temperature unit, the one of their region is marked. The onboarding and the
/// sources show in the screen's place, and finishing or skipping the one, or Back on the other,
/// returns to the settings.
public struct SettingsView: View {
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) private var temperaturePreference: TemperatureUnitPreference
    // SwiftUI builds the onboarding from `body`, outside any container, so it resolves its
    // services in the one this view was made in.
    private let container = Container.current
    @State private var state = ViewState.settings
    // The preferences aren't observable, so the screen keeps the units it shows and writes each
    // pick through to its preference.
    @State private var unit: PressureUnit
    @State private var temperatureUnit: TemperatureUnit
    // The gaps and the rows' height grow with the text; the side margin stays fixed, since a
    // margin that grew would squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .title2) private var rowPadding: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving the pressure and temperature unit preferences from the current
    /// container.
    public init() {
        // Through the macros' stored resolvers, since `unitPreference` is a computed property of
        // self, which can't be read until every stored property, `_unit` included, has a value.
        _unit = State(initialValue: _unitPreference.wrappedValue.unit)
        _temperatureUnit = State(initialValue: _temperaturePreference.wrappedValue.unit)
    }

    public var body: some View {
        // One container for every state, so the inspection hook stays attached as the state changes.
        ZStack {
            content
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .settings:
            settings
        case .onboarding:
            withContainer(container) {
                OnboardingView { state = .settings }
            }
        case .sources:
            SourcesView { state = .settings }
        }
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text("Settings")
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: rowSpacing) {
                    Text("Pressure unit")
                        .font(.titleBold)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(PressureUnit.allCases, id: \.self) { option in
                        row(option.name, symbol: option.dimension.symbol, isSelected: option == unit) {
                            unit = option
                            unitPreference.setUnit(option)
                        }
                    }
                }

                // Beside the pressure's, as the history screen shows both.
                VStack(alignment: .leading, spacing: rowSpacing) {
                    Text("Temperature unit")
                        .font(.titleBold)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(TemperatureUnit.allCases, id: \.self) { option in
                        row(option.name, symbol: option.dimension.symbol, isSelected: option == temperatureUnit) {
                            temperatureUnit = option
                            temperaturePreference.setUnit(option)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: rowSpacing) {
                    Text("About Headfront")
                        .font(.titleBold)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    aboutButton("How Headfront works", hint: "Shows the introduction again.") {
                        state = .onboarding
                    }
                    aboutButton("Sources", hint: "Lists the studies Headfront's figures come from.") {
                        state = .sources
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(margin)
            // The header above names the screen where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle("Settings")
        }
    }

    // Full width and as tall as a unit row, like the onboarding's own buttons.
    private func aboutButton(_ title: String, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: rowHeight)
        }
        .buttonStyle(.bordered)
        .tint(Color.textPrimary)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    // The whole row is the button, full width and at least 64 points tall, so it is easy to hit.
    // The chosen one differs by more than its color: a filled checkmark, bold text and a fill.
    /// The row of a unit named `name`, with `symbol`, which `pick` picks.
    private func row(_ name: String, symbol: String, isSelected: Bool, pick: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button(action: pick) {
            rowLayout {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.titleBold)
                    .accessibilityHidden(true)
                Text("\(name) (\(symbol))")
                    .font(isSelected ? .title2Bold : .title2Regular)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(rowPadding)
            .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
            .foregroundStyle(isSelected ? Color.selectedContent : Color.textPrimary)
            .background {
                if isSelected {
                    shape.fill(Color.selectedFill)
                }
            }
            .overlay {
                shape.strokeBorder(isSelected ? Color.selectedContent : Color.textSecondary, lineWidth: 2)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        // The name alone: VoiceOver would spell the symbol out letter by letter.
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // The checkmark beside the name, or above it at the accessibility sizes, where beside it would
    // squeeze the name into a narrow column and break its words.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
            : AnyLayout(HStackLayout(spacing: rowSpacing))
    }
}

extension SettingsView {
    /// What the screen shows: a case for each state it can be in.
    private enum ViewState: Equatable {
        /// The unit rows and the buttons under them.
        case settings
        /// The onboarding, shown again.
        case onboarding
        /// The studies the onboarding cites.
        case sources
    }
}

extension PressureUnit {
    /// The unit's name, as its row writes it before the symbol and VoiceOver says it.
    fileprivate var name: String {
        switch self {
        case .inchesOfMercury: "Inches of mercury"
        case .hectopascals: "Hectopascals"
        }
    }
}

extension TemperatureUnit {
    /// The unit's name, as its row writes it before the symbol and VoiceOver says it.
    fileprivate var name: String {
        switch self {
        case .fahrenheit: "Fahrenheit"
        case .celsius: "Celsius"
        }
    }
}
