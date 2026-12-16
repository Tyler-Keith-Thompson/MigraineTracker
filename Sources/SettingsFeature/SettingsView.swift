import DependencyInjection
import DesignSystem
import PressureUnits
import SwiftUI

/// The settings screen: the unit every pressure in the app shows in, picked from two large rows.
///
/// The row for the person's unit is marked with a checkmark, a fill and VoiceOver's "selected".
/// Tapping the other row picks it, and the pick is kept for later launches.
public struct SettingsView: View {
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    // The preference isn't observable, so the screen keeps the unit it shows and writes each pick
    // through to the preference.
    @State private var unit: PressureUnit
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

    /// The screen, resolving the pressure unit preference from the current container.
    public init() {
        // Through the macro's stored resolver, since `unitPreference` is a computed property of
        // self, which can't be read until every stored property, `_unit` included, has a value.
        _unit = State(initialValue: _unitPreference.wrappedValue.unit)
    }

    public var body: some View {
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
                        row(option)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(margin)
            // The header above names the screen where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle("Settings")
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    // The whole row is the button, full width and at least 64 points tall, so it is easy to hit.
    // The chosen one differs by more than its color: a filled checkmark, bold text and a fill.
    private func row(_ option: PressureUnit) -> some View {
        let isSelected = option == unit
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button {
            pick(option)
        } label: {
            rowLayout {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.titleBold)
                    .accessibilityHidden(true)
                Text("\(option.name) (\(option.dimension.symbol))")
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
        .accessibilityLabel(option.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // The checkmark beside the name, or above it at the accessibility sizes, where beside it would
    // squeeze the name into a narrow column and break its words.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
            : AnyLayout(HStackLayout(spacing: rowSpacing))
    }

    private func pick(_ option: PressureUnit) {
        unit = option
        unitPreference.setUnit(option)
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
