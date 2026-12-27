import Afluent
import Foundation
import BarometerService
import CalendarService
import CloudSync
import DependencyInjection
import HealthService
import LocationService
import MigraineLog
import MigraineRiskService
import Onboarding
import os
import UsageAnalytics

/// Where each page's decision stands, read from the service that holds it, and the question each
/// permission page asks, for the onboarding.
struct PageDecisions {
    private static let logger = Logger(subsystem: "OnboardingFeature", category: "PageDecisions")
    @ConstructorInjected(Container.barometerService) private var barometerService: BarometerService
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    @ConstructorInjected(Container.analyticsClient) private var analytics: AnalyticsClient
    @ConstructorInjected(Container.migraineRiskService) private var riskService: MigraineRiskService
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.calendarService) private var calendarService: CalendarService
    @ConstructorInjected(Container.deviceSync) private var deviceSync: DeviceSync
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @ConstructorInjected(Container.migraineLogStore) private var log: MigraineLogStore

    /// The pages of `pages` whose decision the person hasn't made, here or elsewhere, in order.
    func undecided(_ pages: [OnboardingPage]) async -> [OnboardingPage] {
        var shown: [OnboardingPage] = []
        for page in pages {
            let decided = await isDecided(page)
            if !decided {
                shown.append(page)
            }
        }
        return shown
    }

    // A read that fails counts as undecided, so the page shows and asks: asking again shows nothing
    // to a person who already answered.
    /// Whether the person has already made the page's decision, here or elsewhere, so a showing of
    /// the unseen pages passes over it. A device without a barometer has no motion access to decide.
    func isDecided(_ page: OnboardingPage) async -> Bool {
        switch page {
        case .weather, .pressure, .headfront:
            false
        case .motion where !barometerService.isAvailable:
            true
        case .sharing:
            analytics.isGranted
        case .mainKind:
            // A person who picked a kind, migraine included, or has logged anything already uses
            // the one-tap button, so the question would only ask what they've shown.
            if kindPreference.isPicked {
                true
            } else {
                await holdsAnEntry()
            }
        case .sync:
            // A person already syncing, or who turned it off, has decided; one whose passes never
            // found an account has never used it, so the page tells of it.
            if !deviceSync.isUntouched {
                true
            } else {
                await step(of: page)?.isDecided ?? false
            }
        case .motion, .location, .notifications, .health, .medications, .calendar:
            await step(of: page)?.isDecided ?? false
        }
    }

    /// Whether the log holds an entry of any kind; false when it can't be read.
    private func holdsAnEntry() async -> Bool {
        let entries = await read("the log", log.entries(in: DateInterval(start: .distantPast, end: .distantFuture)))
        return entries?.isEmpty == false
    }

    /// Where a permission page stands, or nil for a page that asks for no permission or once the
    /// read was cancelled.
    func step(of page: OnboardingPage) async -> PermissionStep? {
        switch page {
        case .motion:
            PermissionStep(barometerService.authorizationStatus)
        case .location:
            await PermissionStep(locationService.authorizationStatus)
        case .notifications:
            await read("notifications", riskService.notificationPermission()).map(PermissionStep.init)
        case .health:
            await read("Health", healthService.featureAccess()).map(PermissionStep.init) ?? .undecided
        case .medications:
            await read("the medications", healthService.medicationAccess()).map(PermissionStep.init) ?? .undecided
        case .calendar:
            PermissionStep(calendarService.access)
        case .sync:
            PermissionStep(deviceSync.status)
        case .weather, .pressure, .headfront, .sharing, .mainKind:
            nil
        }
    }

    /// Asks the page's question and waits for the answer. For sync, which is on until turned off,
    /// that turns it off.
    ///
    /// - Returns: What asking came to.
    func ask(_ page: OnboardingPage) async -> Asked {
        switch page {
        case .motion: await ask(barometerService.requestAuthorization())
        case .location: await ask(locationService.requestWhenInUseAuthorization())
        case .notifications: await ask(riskService.requestNotificationPermission())
        case .health: await ask(healthService.requestFeatureAuthorization())
        case .medications: await ask(healthService.requestMedicationAuthorization())
        case .calendar: await ask(calendarService.requestAccess())
        // The change runs to its end whatever happens here; this waits for it before going on.
        case .sync: return await turnSyncOff()
        case .weather, .pressure, .headfront, .sharing, .mainKind: break
        }
        return .goesOn
    }

    /// The answer of `request`, or nil once it fails, logged, or is cancelled.
    private func read<Answer>(_ name: String, _ request: any AsynchronousUnitOfWork<Answer>) async -> Answer? {
        do {
            return try await request.execute()
        } catch is CancellationError {
            // The page went away meanwhile.
            return nil
        } catch {
            Self.logger.notice("Checking \(name, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Turns sync off, and returns what that came to; once cancelled, as the page went away, what became
    /// of it isn't known.
    private func turnSyncOff() async -> Asked {
        do {
            _ = try await deviceSync.setEnabled(false).execute()
            return .syncTurnedOff
        } catch is CancellationError {
            return .goesOn
        } catch {
            Self.logger.error("Turning sync off failed: \(String(describing: error), privacy: .public)")
            return .syncStillOn
        }
    }

    // Whatever the answer, or a failure, the onboarding goes on: the app works without any of these,
    // so the answer itself isn't needed here.
    private func ask<Answer>(_ request: any AsynchronousUnitOfWork<Answer>) async {
        do {
            _ = try await request.execute()
        } catch is CancellationError {
            // The request throws this once cancelled, which means the page went away; the caller's
            // next step then does nothing.
        } catch {
            // A device with no barometer, or none of Health's data, ends up here; the app goes on
            // without it.
            Self.logger.notice("Asking for a permission failed: \(String(describing: error), privacy: .public)")
        }
    }
}

extension PageDecisions {
    /// What asking a page's question came to.
    enum Asked: Hashable {
        /// The onboarding goes on, whatever the answer.
        case goesOn
        /// Sync was turned off, and the onboarding goes on.
        case syncTurnedOff
        /// Sync couldn't be turned off: the page stays and says so, as the person would otherwise believe
        /// it was off.
        case syncStillOn
    }
}
