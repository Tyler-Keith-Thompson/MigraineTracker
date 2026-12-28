import SwiftUI

/// What stands over a history chart at the top of its plot: the moment selected's callout, or, once
/// a migraine is added there, the callout that says so.
enum ChartCallout: View {
    /// The moment selected.
    case moment(MomentCallout)
    /// The migraine just added.
    case added(AddedMigraineCallout)

    /// This callout, the moment's leaving out the time and the chart's value when `isCompact`; the
    /// added migraine's is the same at every width.
    func compact(_ isCompact: Bool) -> ChartCallout {
        switch self {
        case .moment(let callout): .moment(callout.compact(isCompact))
        case .added: self
        }
    }

    var body: some View {
        switch self {
        case .moment(let callout): callout
        case .added(let callout):
            callout.anchorPreference(key: AddedCalloutBoundsKey.self, value: .bounds) { $0 }
        }
    }
}
