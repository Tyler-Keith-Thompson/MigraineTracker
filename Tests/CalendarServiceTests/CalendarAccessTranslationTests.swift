// The translation from EventKit's status, on iOS alone, where the app asks for the calendar: the
// simulator runs it (CalendarServiceTestsSimulator), the Mac skips it.
#if canImport(EventKit) && os(iOS)
@testable import CalendarService
import EventKit
import Testing

@Suite("CalendarAccess from EventKit")
struct CalendarAccessTranslationTests {
    @Test("Full access reads events, a restriction is told apart from a refusal, and write-only access reads none")
    func onlyFullAccessReadsEventsAndARestrictionIsItsOwn() {
        let statuses: [EKAuthorizationStatus] = [.notDetermined, .fullAccess, .writeOnly, .denied, .restricted]
        let expected: [CalendarAccess] = [.notDetermined, .allowed, .refused, .refused, .restricted]

        let actual = statuses.map(CalendarAccess.init)

        #expect(actual == expected)
    }
}
#endif
