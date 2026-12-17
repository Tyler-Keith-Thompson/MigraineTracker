import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// Every test scrubs over five hours of the weather from 2026-12-16 00:00 UTC, one point an hour,
// with a migraine at 3:10, so the moments are the hours from midnight to 4:00.
@Suite
struct TimelineScrubTests {
    @Test func nothingIsSelectedToStartWith() {
        let sut = TimelineScrub()

        #expect(sut.phase == .idle)
        #expect(sut.selected == nil)
        #expect(sut.pulse == TimelineScrub().pulse)
        #expect(sut.pulse.count == 0)
        #expect(sut.pulse.feedback == nil)
    }

    @Test func aFingerTouchingDownScrubsTheMomentUnderItAndCallsForASelection() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: [midnight + 3 * 3_600 + 600]
        )
        let expectedPhase = TimelineScrub.Phase.scrubbing(midnight + 3_600)
        let expectedCount = 1
        let expectedFeedback = PressureMoment.Feedback.selection

        let actual = TimelineScrub().applying(.drag(midnight + 3_600 + 900), over: moments)

        #expect(actual.phase == expectedPhase)
        #expect(actual.pulse.count == expectedCount)
        #expect(actual.pulse.feedback == expectedFeedback)
    }

    @Test func slidingWithinTheMomentKeepsThePulse() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: [midnight + 3 * 3_600 + 600]
        )
        let touched = TimelineScrub().applying(.drag(midnight + 3_600 + 900), over: moments)

        let actual = touched.applying(.drag(midnight + 3_600 + 3_000), over: moments)

        #expect(actual == touched)
    }

    @Test func slidingIntoAnotherMomentAdvancesThePulseAndIntoAMigrainesCallsForAnImpact() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: [midnight + 3 * 3_600 + 600]
        )
        let touched = TimelineScrub().applying(.drag(midnight + 3_600), over: moments)
        let expectedPlain = TimelineScrub.Pulse(count: 2, feedback: .selection)
        let expectedMigraine = TimelineScrub.Pulse(count: 3, feedback: .impact)

        let plain = touched.applying(.drag(midnight + 2 * 3_600), over: moments)
        let migraine = plain.applying(.drag(midnight + 3 * 3_600), over: moments)

        #expect(plain.pulse == expectedPlain)
        #expect(plain.phase == .scrubbing(midnight + 2 * 3_600))
        #expect(migraine.pulse == expectedMigraine)
    }

    @Test func liftingTheFingerHoldsTheMomentAndKeepsThePulse() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: [midnight + 3 * 3_600 + 600]
        )
        let touched = TimelineScrub().applying(.drag(midnight + 3_600), over: moments)
        let expectedPhase = TimelineScrub.Phase.held(midnight + 3_600)

        let actual = touched.applying(.lift, over: moments)

        #expect(actual.phase == expectedPhase)
        #expect(actual.pulse == touched.pulse)
        #expect(actual.selected == midnight + 3_600)
    }

    @Test func liftingWithNoFingerDownChangesNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: []
        )
        let held = TimelineScrub().applying(.drag(midnight), over: moments).applying(.lift, over: moments)

        let fromIdle = TimelineScrub().applying(.lift, over: moments)
        let fromHeld = held.applying(.lift, over: moments)

        #expect(fromIdle == TimelineScrub())
        #expect(fromHeld == held)
    }

    @Test func touchingDownOnTheHeldMomentCallsForNothingAndOnAnotherCallsForOne() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: []
        )
        let held = TimelineScrub().applying(.drag(midnight), over: moments).applying(.lift, over: moments)
        let expectedOther = 2

        let same = held.applying(.drag(midnight + 60), over: moments)
        let other = held.applying(.drag(midnight + 4 * 3_600), over: moments)

        #expect(same.pulse == held.pulse)
        #expect(same.phase == .scrubbing(midnight))
        #expect(other.pulse.count == expectedOther)
    }

    @Test func clearingSelectsNothingAndKeepsThePulseSoTheNextTouchCallsForOneAgain() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: []
        )
        let held = TimelineScrub().applying(.drag(midnight), over: moments).applying(.lift, over: moments)
        let expectedCount = 2

        let cleared = held.applying(.clear, over: moments)
        let touchedAgain = cleared.applying(.drag(midnight), over: moments)

        #expect(cleared.phase == .idle)
        #expect(cleared.pulse == held.pulse)
        #expect(touchedAgain.pulse.count == expectedCount)
    }

    @Test func aStepFromNothingHoldsTheFirstMomentForwardAndTheLastBack() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: []
        )
        let expectedForward = TimelineScrub.Phase.held(midnight)
        let expectedBack = TimelineScrub.Phase.held(midnight + 4 * 3_600)

        let forward = TimelineScrub().applying(.step(1), over: moments)
        let back = TimelineScrub().applying(.step(-1), over: moments)

        #expect(forward.phase == expectedForward)
        #expect(back.phase == expectedBack)
        #expect(forward.pulse == TimelineScrub().pulse)
        #expect(back.pulse == TimelineScrub().pulse)
    }

    @Test func aStepMovesTheHeldMomentThatManyOnStoppingAtTheEndsAndCallsForNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: [midnight + 3 * 3_600 + 600]
        )
        let held = TimelineScrub().applying(.drag(midnight + 3_600), over: moments).applying(.lift, over: moments)
        let expectedTwoOn = TimelineScrub.Phase.held(midnight + 3 * 3_600)
        let expectedBackPastStart = TimelineScrub.Phase.held(midnight)
        let expectedPastEnd = TimelineScrub.Phase.held(midnight + 4 * 3_600)

        let twoOn = held.applying(.step(2), over: moments)
        let backPastStart = held.applying(.step(-5), over: moments)
        let pastEnd = twoOn.applying(.step(3), over: moments)
        let none = held.applying(.step(0), over: moments)

        #expect(twoOn.phase == expectedTwoOn)
        #expect(twoOn.pulse == held.pulse)
        #expect(backPastStart.phase == expectedBackPastStart)
        #expect(pastEnd.phase == expectedPastEnd)
        #expect(none == held)
    }

    @Test func aStepWhileScrubbingHoldsTheMomentSteppedTo() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: []
        )
        let touched = TimelineScrub().applying(.drag(midnight + 3_600), over: moments)
        let expectedPhase = TimelineScrub.Phase.held(midnight)

        let actual = touched.applying(.step(-1), over: moments)

        #expect(actual.phase == expectedPhase)
        #expect(actual.pulse == touched.pulse)
    }

    @Test func withNoMomentsADragOrAStepChangesNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let full = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let empty = PressureMoments(timelines: [PressureTimeline(entries: [], source: .weather, unit: .hectopascals)], migraines: [midnight])
        let touched = TimelineScrub().applying(.drag(midnight), over: full)
        let expectedCleared = TimelineScrub.Phase.idle
        let expectedLifted = TimelineScrub.Phase.held(midnight)

        let actions: [TimelineScrub.Action] = [.drag(midnight + 3_600), .step(1), .step(-1)]
        let unchanged = actions.map { touched.applying($0, over: empty) }
        let lifted = touched.applying(.lift, over: empty)
        let cleared = touched.applying(.clear, over: empty)

        #expect(unchanged.allSatisfy { $0 == touched })
        #expect(TimelineScrub().applying(.step(1), over: empty) == TimelineScrub())
        #expect(lifted.phase == expectedLifted)
        #expect(cleared.phase == expectedCleared)
        #expect(touched.moment(in: empty) == nil)
    }

    @Test func theSelectedMomentIsTheOneTheMomentsHoldNow() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let timeline = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)
        let before = PressureMoments(timelines: [timeline], migraines: [])
        let after = PressureMoments(timelines: [timeline], migraines: [midnight + 3 * 3_600 + 600])
        let held = TimelineScrub().applying(.drag(midnight + 3 * 3_600), over: before).applying(.lift, over: before)
        let expectedMigraines = [midnight + 3 * 3_600 + 600]

        let actual = try #require(held.moment(in: after))

        #expect(actual.interval.start == midnight + 3 * 3_600)
        #expect(actual.migraines == expectedMigraines)
        #expect(TimelineScrub().moment(in: after) == nil)
    }
}
