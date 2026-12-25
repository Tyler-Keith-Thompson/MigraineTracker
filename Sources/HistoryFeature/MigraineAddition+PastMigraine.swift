import Foundation
import MigraineLog
import PressureTimelineModule
import SwiftUI

// Apart from the add at a moment, so that file stays short. A sheet before the add, unlike the
// chart's one tap: the person asked to give a date and time, so the wheel is the step they came for,
// and Save is the add. It ends in the same add as a tap on the chart, so the migraine is marked,
// listed, offered for Undo and copied to Health the same way.
extension MigraineAddition {
    // No lower bound tied to the period: the person may remember a migraine from before the charts'
    // span. A moment of no length at now opens the wheel at now, the latest start it allows, since a
    // migraine can't have started later.
    /// Opens the sheet for a past migraine of the main kind, its wheel at now and reaching back as far
    /// as the person likes, unless one can't be added now.
    func openPastMigraine() {
        guard canAdd else { return }
        startChange = .adding(BackdatedStart(in: DateInterval(start: now, duration: 0), notBefore: .distantPast, now: now))
    }

    /// The sheet that gives the start of a past migraine, its wheel at the start `backdate` holds.
    func pastMigraineSheet(_ backdate: BackdatedStart) -> MigraineStartSheet {
        MigraineStartSheet(
            kind: kind,
            purpose: .addition,
            range: backdate.range,
            start: Binding {
                backdate.start
            } set: { date in
                if case .adding = startChange {
                    startChange = .adding(backdate.moved(to: date))
                }
            },
            isSaving: addition.isBusy || triggers.isSaving,
            dates: dates,
            save: savePastMigraine,
            cancel: { startChange = .closed }
        )
    }

    /// Adds the past migraine at the start the sheet shows, and closes it.
    private func savePastMigraine() {
        guard case .adding(let backdate) = startChange, !addition.isBusy, !triggers.isSaving else { return }
        add(AddedMigraine(start: backdate, origin: .dateAndTime))
    }
}
