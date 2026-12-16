import Afluent
import BarometerService
import DependencyInjection
import DesignSystem
import LocationService
import os
import PressureHistory
import SwiftUI
import UIKit

/// The home screen: the air pressure now, in very large type, with the time it was read.
///
/// While the screen shows, it reads the barometer and keeps every reading in the pressure history,
/// with roughly where it was taken when the person has let the app use their location.
/// It says so when the device has no barometer, and when the person has turned motion access off
/// it offers a button that opens the app's page in Settings.
public struct HomeView: View {
    nonisolated private static let logger = Logger(subsystem: "HomeFeature", category: "HomeView")
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    @State private var state = ViewState.waiting
    // The gaps between lines grow with the text; the side margin stays fixed, since a margin that
    // grew would squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .title) private var sectionSpacing: CGFloat = 32
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen, resolving the barometer, the pressure history and the location service from the
    /// current container.
    public init() { }

    public var body: some View {
        // Centered when it fits, and scrolling rather than truncating when the largest text sizes
        // make it taller than the screen.
        GeometryReader { geometry in
            ScrollView {
                content
                    .padding(margin)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .animation(reduceMotion ? nil : .smooth, value: state)
        .task {
            await showAndRecordReadings()
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .waiting:
            message(title: "Reading the air pressure", detail: "The barometer's first reading is on its way.")
        case .reading(let reading):
            pressure(PressureReadingLabel(reading, locale: locale, calendar: calendar, timeZone: timeZone))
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
            Text(label.updated)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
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
