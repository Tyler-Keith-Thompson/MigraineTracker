import BarometerService

extension DeviceFamily {
    // A byte per family, as sources have (PressureSource+SealedCode.swift), 0 kept for a reading with
    // none. Codes are never reused: a family that goes keeps its code unassigned. Hourly summaries
    // name their family by the same codes.
    /// The byte a sealed reading or summary names this family by.
    var code: UInt8 {
        switch self {
        case .iPhone: 1
        case .iPad: 2
        }
    }
}

extension DeviceFamily? {
    /// The family `code` names, `.none` for 0, or nil when it names one this version doesn't know.
    init?(code: UInt8) {
        switch code {
        case 0: self = .none
        case 1: self = .some(.iPhone)
        case 2: self = .some(.iPad)
        default: return nil
        }
    }
}
