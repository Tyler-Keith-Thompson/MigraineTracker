import BarometerService
import CalendarService
import CloudSync
import HealthService
import LocalNotificationsModule
import LocationService
import MigraineRiskService

/// Where a permission page stands: what the person has answered, or that the question is up.
enum PermissionStep: Hashable {
    /// The answer is being read, as the page opens.
    case checking
    /// The person hasn't been asked: the page offers to ask.
    case undecided
    /// The system's question is showing.
    case asking
    /// The person allowed it, on this launch or an earlier one.
    case allowed
    /// The person refused it, or a restriction on the device forbids it.
    case refused
    /// Turning sync off failed: the page says it is still on, and offers to try again or go on.
    case notTurnedOff
}

extension PermissionStep {
    /// Where the motion page stands once the barometer's authorization is `status`.
    init(_ status: MotionAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .undecided
        case .authorized: self = .allowed
        case .restricted, .denied: self = .refused
        }
    }

    /// Where the location page stands once the location's authorization is `status`.
    init(_ status: LocationAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .undecided
        case .authorizedWhenInUse: self = .allowed
        case .restricted, .denied: self = .refused
        }
    }
}

extension PermissionStep {
    /// Where the notifications page stands once the permission is `permission`.
    init(_ permission: NotificationPermission) {
        switch permission {
        case .undecided: self = .undecided
        case .allowed: self = .allowed
        case .denied: self = .refused
        }
    }

    // HealthKit never says which kinds the person shares: asked is as far as the app can tell. A
    // device without Health data has nothing to ask, which the page says as its refusal.
    /// Where the Health page stands once the access is `access`.
    init(_ access: HealthFeatureAccess) {
        switch access {
        case .notRequested: self = .undecided
        case .requested: self = .allowed
        case .unavailable: self = .refused
        }
    }

    // None shared reads as not asked: HealthKit asks again about any medication the person
    // hasn't decided on, so asking again can still get some.
    /// Where the medications page stands once the access is `access`.
    init(_ access: MedicationAccess) {
        switch access {
        case .noneShared: self = .undecided
        case .shared: self = .allowed
        case .unavailable: self = .refused
        }
    }

    /// Where the calendar page stands once the access is `access`.
    init(_ access: CalendarAccess) {
        switch access {
        case .notDetermined: self = .undecided
        case .allowed: self = .allowed
        case .refused, .restricted: self = .refused
        }
    }

    // On until turned off, so only off is an answer; anything else, a pass not yet ended included,
    // offers to keep it on or turn it off.
    /// Where the sync page stands once the last pass left syncing at `status`.
    init(_ status: SyncStatus?) {
        self = status == .off ? .refused : .undecided
    }

    /// Whether the person has answered, so a showing of the pages not yet seen passes over the page.
    var isDecided: Bool {
        self == .allowed || self == .refused
    }
}
