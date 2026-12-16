import Afluent
import BarometerService
import DependencyInjection
import DesignSystem
import LocationService
import MigraineLog
import os
import PressureHistory
import PressureUnits
import SwiftUI
import UIKit

/// The home screen: the air pressure now, in very large type and the person's unit, with the time
/// it was read.
///
/// The unit is the one the person picked in Settings, read again each time the screen appears.
///
/// While the screen shows, it reads the barometer and keeps every reading in the pressure history,
/// with roughly where it was taken when the person has let the app use their location.
/// It says so when the device has no barometer, and when the person has turned motion access off
/// it offers a button that opens the app's page in Settings.
///
/// At the bottom of the screen, whatever the barometer is doing and however large the text, a large
/// "I have a migraine" button logs a migraine starting now, by the migraine log's clock. Above the
/// pressure, the screen then says in large text when it was logged, or that it wasn't saved. The
/// button is off while a migraine is being saved, so a double tap logs one; each tap after the
/// confirmation logs another. A migraine tapped for is kept even when the person leaves the screen
/// before it is saved.
public struct HomeView: View {
    nonisolated private static let logger = Logger(subsystem: "HomeFeature", category: "HomeView")
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @State private var state = ViewState.waiting
    // Apart from `state`: the log button works whatever the barometer is doing, so the screen shows
    // one of each, and one enum of both would need a case for every pair.
    @State private var logState = MigraineLogState.ready
    // An input to how a reading renders rather than a state of its own. The preference isn't
    // observable, so the screen reads it when it is made and again each time it appears.
    @State private var unit: PressureUnit
    // The gaps between lines grow with the text; the side margin stays fixed, since a margin that
    // grew would squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .title) private var sectionSpacing: CGFloat = 32
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title) private var logButtonHeight: CGFloat = 72
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving the barometer, the pressure history, the location service, the
    /// pressure unit preference, the migraine log and its clock from the current container.
    public init() {
        // Through the macro's stored resolver, since `unitPreference` is a computed property of
        // self, which can't be read until every stored property, `_unit` included, has a value.
        _unit = State(initialValue: _unitPreference.wrappedValue.unit)
    }

    public var body: some View {
        // Centered when it fits, and scrolling rather than truncating when the largest text sizes
        // make it taller than the space above the button.
        GeometryReader { geometry in
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: sectionSpacing) {
                        migraineLogWords
                        content
                    }
                    .padding(margin)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                // The words appear at the top of what scrolls; a person who had scrolled down to the
                // time of the reading is brought back up to them.
                .onChange(of: logState) {
                    guard logWords(for: logState) != nil else { return }
                    withAnimation(reduceMotion ? nil : .smooth) {
                        scroller.scrollTo(Self.migraineLogWordsID, anchor: .top)
                    }
                }
            }
        }
        // Pinned below what scrolls rather than in it, so the button is on screen at every text size
        // without scrolling. The words stay in what scrolls, at its top: at the largest text sizes
        // they run to more lines than a pinned bar could hold and leave room for the pressure, and
        // at the end of what scrolls they would start below what shows.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            migraineLogButton
                .padding(.horizontal, margin)
                .padding(.vertical, lineSpacing)
                .background(.background)
        }
        .animation(reduceMotion ? nil : .smooth, value: state)
        .animation(reduceMotion ? nil : .smooth, value: logState)
        .task {
            unit = unitPreference.unit
            await showAndRecordReadings()
        }
        // Started by the tap through the state, as LocationPermissionView asks for the location, so a
        // tap while it runs finds the button off. The write itself runs apart from this task (`append`).
        .task(id: logState) {
            await save(logState)
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .waiting:
            message(title: "Reading the air pressure", detail: "The barometer's first reading is on its way.")
        case .reading(let reading):
            pressure(PressureReadingLabel(reading, in: unit, locale: locale, calendar: calendar, timeZone: timeZone))
        case .unavailable:
            message(title: "No barometer", detail: "This device can't measure the air pressure.")
        case .notAuthorized:
            VStack(spacing: sectionSpacing) {
                message(
                    title: "Motion access is off",
                    detail: "Turn on Motion & Fitness in Settings to read the barometer."
                )
                Button("Open Settings") {
                    openSettings()
                }
                .accessibilityLabel("Open Settings to turn on Motion & Fitness")
                .font(.titleBold)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    private func pressure(_ label: PressureReadingLabel) -> some View {
        VStack(spacing: lineSpacing) {
            // At the largest text sizes the figure is wider than the screen: it takes the largest
            // of these that fits on one line, rather than wrap or truncate a digit.
            ViewThatFits(in: .horizontal) {
                figure(label.pressure)
                figure(label.pressure).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                figure(label.pressure).dynamicTypeSize(...DynamicTypeSize.large)
            }
            Text(label.unit)
                .font(.titleBold)
                .foregroundStyle(Color.textSecondary)
            // Wraps rather than truncates at the largest text sizes, where the stack around it
            // would otherwise hold it to one line.
            Text(label.updated)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label.accessibilityLabel)
        .accessibilityIdentifier("pressure")
    }

    private func figure(_ text: String) -> some View {
        Text(text)
            .displayFont()
            .foregroundStyle(Color.textPrimary)
    }

    private func message(title: String, detail: String) -> some View {
        VStack(spacing: messageSpacing) {
            Text(title)
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pressure")
    }

    /// The identifier the words after a tap scroll into sight by.
    private static let migraineLogWordsID = "migraineLog"

    @ViewBuilder private var migraineLogWords: some View {
        if let words = logWords(for: logState) {
            Text(words)
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .id(Self.migraineLogWordsID)
                .accessibilityIdentifier("migraineLog")
        }
    }

    private var migraineLogButton: some View {
        Button {
            logState = .saving(MigraineEntry(start: clock.now))
        } label: {
            Text("I have a migraine")
                .font(.titleBold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: logButtonHeight)
        }
        // The prominent style draws its label in white, which the text color must not override.
        .buttonStyle(.borderedProminent)
        .tint(Color.actionPrimary)
        .controlSize(.extraLarge)
        .disabled(logState.isSaving)
        .accessibilityLabel("I have a migraine")
        .accessibilityHint("Logs a migraine starting now.")
        .accessibilityIdentifier("logMigraine")
    }

    /// What the screen says above the button in `logState`, or nil when it says nothing.
    private func logWords(for logState: MigraineLogState) -> String? {
        switch logState {
        case .ready, .saving:
            nil
        case .logged(let entry):
            "Migraine logged at \(entry.start.formatted(timeOfDay))"
        case .failed:
            "Your migraine wasn't saved. Tap the button to try again."
        }
    }

    /// The time of day a migraine was logged at, in the screen's locale, calendar and time zone.
    private var timeOfDay: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
    }

    private func openSettings() {
        if let settings = URL(string: UIApplication.openSettingsURLString) {
            openURL(settings)
        }
    }

    // Each save, with the location it waits for, runs as a child of a discarding task group rather
    // than inline, so a slow lookup or store never holds the next reading back from the screen, and
    // rather than as a Task of its own, so leaving the screen cancels the saves still running along
    // with the readings.
    private func showAndRecordReadings() async {
        let historyStore = historyStore
        let locationService = locationService
        await withDiscardingTaskGroup { group in
            do throws(BarometerError) {
                for try await reading in barometerService.readings() {
                    show(.reading(reading))
                    group.addTask {
                        await Self.save(reading, locatedBy: locationService, to: historyStore)
                    }
                }
            } catch {
                show(ViewState(error))
            }
        }
    }

    private func show(_ newState: ViewState) {
        guard !Task.isCancelled else { return }
        state = newState
    }

    private func save(_ logState: MigraineLogState) async {
        guard case .saving(let entry) = logState else { return }
        // Awaiting a task's value doesn't cancel it: when the screen goes away meanwhile, this waits
        // for the save to finish and then writes nothing.
        let result = await Self.append(entry, to: migraineLog).value
        guard !Task.isCancelled else { return }
        self.logState = result
        // VoiceOver says the words that appear, which a person who can't see them would otherwise
        // have to go looking for after the tap.
        if let words = logWords(for: result) {
            AccessibilityNotification.Announcement(words).post()
        }
    }

    // The write runs in a task of its own rather than in the screen's: going to History mid-save
    // cancels the screen's task, which would cancel the write and drop the migraine the person tapped
    // for without a word. Only the words that follow belong to the screen, so a screen that went away
    // skips them. Rejected: Afluent's `run()`, which hands back no result to say whether it saved.
    /// The work of keeping `entry` in `log`, started now and not cancelled with the screen, ending in
    /// what the screen says after it.
    nonisolated private static func append(_ entry: MigraineEntry, to log: MigraineLogStore) -> Task<MigraineLogState, Never> {
        Task {
            do {
                try await log.append(entry).execute()
                return .logged(entry)
            } catch let error as MigraineLogError {
                // Payload-free, so it names the failure and carries nothing the person recorded.
                logger.error("Logging a migraine failed: \(String(describing: error), privacy: .public)")
                return .failed
            } catch {
                // The store throws nothing else, but an error of unknown shape could carry a value.
                logger.error("Logging a migraine failed: \(String(describing: error), privacy: .private)")
                return .failed
            }
        }
    }

    // A failed save is logged and the screen goes on showing the reading: the person can do nothing
    // about it, and the next reading tries again. A reading with no location (the person said no, or
    // the device couldn't tell) is still kept, just without the place.
    nonisolated private static func save(
        _ reading: PressureReading,
        locatedBy locationService: LocationService,
        to historyStore: PressureHistoryStore
    ) async {
        let location = try? await locationService.currentLocation().execute()
        let located = reading.located(at: location.map(BarometerService::Coordinate.init))
        do {
            try await historyStore.append([located]).execute()
        } catch is CancellationError {
            logger.debug("Saving a reading was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.error("Saving a reading failed: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.error("Saving a reading failed: \(String(describing: error), privacy: .private)")
        }
    }
}

extension HomeView {
    /// What the screen shows: a case for each state it can be in.
    private enum ViewState: Equatable {
        case waiting
        case reading(PressureReading)
        case unavailable
        case notAuthorized

        /// The state that `error` ended the readings in.
        init(_ error: BarometerError) {
            switch error {
            case .unavailable: self = .unavailable
            case .notAuthorized: self = .notAuthorized
            }
        }
    }
}

extension HomeView {
    /// Where logging a migraine stands: a case for each thing the button and the words below it
    /// can show.
    private enum MigraineLogState: Hashable {
        /// Nothing logged since the screen appeared; the button is on.
        case ready
        /// The entry is being saved; the button is off, so a second tap logs nothing.
        case saving(MigraineEntry)
        /// The entry was saved; the screen says when the migraine started.
        case logged(MigraineEntry)
        /// The entry couldn't be saved; the screen says so, and the button is on to try again.
        case failed

        /// Whether an entry is being saved.
        var isSaving: Bool {
            if case .saving = self { true } else { false }
        }
    }
}

extension PressureReading {
    /// The same reading, taken at `location`.
    fileprivate func located(at location: BarometerService::Coordinate?) -> PressureReading {
        PressureReading(pressure: pressure, timestamp: timestamp, source: source, location: location)
    }
}

// The location service's coordinate and the barometer's are the same two numbers, each module
// keeping its own rather than one service importing the other; this screen, which uses both, maps
// one to the other.
extension BarometerService::Coordinate {
    /// The point `coordinate` holds.
    fileprivate init(_ coordinate: LocationService::Coordinate) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
