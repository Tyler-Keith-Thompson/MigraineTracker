import BarometerService
import LocationService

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
