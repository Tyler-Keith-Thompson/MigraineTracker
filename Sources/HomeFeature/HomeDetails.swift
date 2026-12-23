import DesignSystem
import MigraineLog
import MigrainePrediction
import PressureUnits
import SwiftUI

// What a person reads when they want more than the glance: closed until they open it, so the screen's
// job (what the pressure is doing, the risk, the button) fits on one screen, and open again on the
// next appearance if they left it open (HomeModel). Rejected: a DisclosureGroup, whose label and
// chevron are the system's and whose content a view test can't open.
// In a regular width there is room to show them, so they are a card beside the risk's with no
// button, and the main risk in full goes in the risk's own card (MigraineRiskView's inFull).
/// The home screen's details, under a "Details" button that opens and closes them: the barometer's
/// reading here, the pressure's change over the day, the main risk in full with how sure it is, and
/// a line for each other kind's risk; or, shown open, the same but the main risk, in a card.
struct HomeDetails: View {
    /// How the details show.
    enum Presentation: Equatable {
        /// Under a button that opens and closes them, the main risk in full among them.
        case disclosure
        /// Open in a card with no button, leaving the main risk to its own card.
        case open
    }

    /// How the details show.
    let presentation: Presentation
    /// Whether the details show, under the button.
    @Binding var isOpen: Bool
    /// The line about the device's barometer, or `nil` when there is none to say.
    let local: LocalPressureLabel?
    /// The pressure's change over 24 hours, or `nil` while the readings can't tell it.
    let dayChange: String?
    /// The risks, or `nil` while the first are worked out.
    let risk: RiskDetails?
    @ScaledSpacing(.betweenItems) private var itemSpacing
    @ScaledSpacing(.withinItem) private var lineSpacing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Whether there is anything to show, without which the button doesn't show either.
    var holdsAnything: Bool {
        local != nil || dayChange != nil || holdsMainRisk || !(risk?.others.isEmpty ?? true)
    }

    /// Whether the main risk in full is among the details.
    private var holdsMainRisk: Bool {
        presentation == .disclosure && !(risk?.label.details.isEmpty ?? true)
    }

    var body: some View {
        if holdsAnything, presentation == .open {
            Card {
                content
                    .frame(maxHeight: .infinity, alignment: .topLeading)
            }
            .accessibilityIdentifier("homeDetailsCard")
        } else if holdsAnything {
            VStack(alignment: .leading, spacing: lineSpacing) {
                Button {
                    withAnimation(reduceMotion ? nil : .smooth) {
                        isOpen.toggle()
                    }
                } label: {
                    HStack(spacing: lineSpacing) {
                        Text("Details")
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.leadingText)
                .accessibilityLabel("Details")
                .accessibilityValue(isOpen ? "Shown" : "Hidden")
                .accessibilityHint("\(isOpen ? "Hides" : "Shows") the barometer, the day's change and the risk in full.")
                .accessibilityIdentifier("homeDetails")
                if isOpen {
                    Card {
                        content
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: itemSpacing) {
            if let local {
                LocalPressureView(label: local)
            }
            if let dayChange {
                Text(dayChange)
                    .font(.bodyRegular.monospacedDigit())
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Pressure \(dayChange)")
                    .accessibilityIdentifier("pressureDayChange")
            }
            if let risk {
                if holdsMainRisk {
                    riskLines(risk.label)
                }
                ForEach(risk.others, id: \.text) { other in
                    otherKindLine(other)
                }
            }
        }
    }

    // VoiceOver hears these at the badge, in its one sentence (MigraineRiskView), so here they're
    // hidden from it rather than said twice.
    @ViewBuilder private func riskLines(_ label: MigraineRiskLabel) -> some View {
        if !label.details.isEmpty {
            VStack(alignment: .leading, spacing: lineSpacing) {
                Text(label.title)
                    .font(.bodyEmphasized)
                    .foregroundStyle(Color.ink)
                ForEach(label.details, id: \.self) { detail in
                    Text(detail)
                        .font(.bodyRegular.monospacedDigit())
                        .foregroundStyle(Color.inkMuted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
        }
    }

    // The level's symbol in its color beside the words, as the badge has it, so each kind's line
    // reads at a glance.
    private func otherKindLine(_ other: KindRiskLabel) -> some View {
        symbolLayout {
            if let level = other.level {
                Image(systemName: level.symbolName)
                    .foregroundStyle(level.color)
                    .accessibilityHidden(true)
            }
            Text(other.text)
                .foregroundStyle(other.level == nil ? Color.inkMuted : Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(other.level == nil ? .bodyRegular : .bodyEmphasized)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(other.accessibilityLabel)
        .accessibilityIdentifier("otherKindRisk")
    }

    // Beside the words it squeezes them into a narrow column at the accessibility sizes, so there the
    // symbol goes above.
    private var symbolLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: lineSpacing))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: lineSpacing))
    }
}

extension RiskLevel {
    /// The color of the level's symbol: `Color.front`, `Color.amber` or `Color.signal`.
    fileprivate var color: Color {
        switch self {
        case .low: .front
        case .moderate: .amber
        case .high: .signal
        }
    }
}

extension HomeDetails {
    /// The home screen's details for what it shows: open while `model` says so, the barometer and the
    /// day's change from a reading, and the risks in full.
    ///
    /// - Parameters:
    ///   - model: What the screen keeps between appearances: the risks and whether the details are open.
    ///   - state: What the screen shows of the pressure.
    ///   - mainKind: The person's main kind of pain.
    ///   - unit: The unit the pressure is shown in.
    ///   - locale: The language and region the words and numbers are written for.
    ///   - deviceName: What the words call this device, whose barometer they name.
    ///   - presentation: How the details show.
    @MainActor
    init(
        model: HomeModel,
        state: HomeView.ViewState,
        mainKind: PainKind,
        unit: PressureUnit,
        locale: Locale,
        deviceName: String,
        presentation: Presentation
    ) {
        let isOpen = Binding { model.showsDetails } set: { model.showsDetails = $0 }
        let risk = model.risk.details(mainKind: mainKind, unit: unit, locale: locale)
        guard case .reading(let shown, let tendency, _) = state else {
            self.init(presentation: presentation, isOpen: isOpen, local: nil, dayChange: nil, risk: risk)
            return
        }
        self.init(
            presentation: presentation,
            isOpen: isOpen,
            local: shown.localLabel(in: unit, locale: locale, deviceName: deviceName),
            dayChange: PressureTendencyLabel(tendency, in: unit, locale: locale).twentyFourHours,
            risk: risk
        )
    }
}
