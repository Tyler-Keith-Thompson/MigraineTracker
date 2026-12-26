import Foundation
import Synchronization
import Testing
import WatchTransfer

// A message is answered exactly once, whatever becomes of it.
@Suite
struct WatchMessageTests {
    @Test func theFirstReplyAloneIsSent() {
        let answers = Mutex<[[String: Data]]>([])
        let expected = [["first": Data([1])]]

        do {
            let sut = WatchMessage(contents: [:]) { answer in answers.withLock { $0.append(answer) } }
            sut.reply(["first": Data([1])])
            sut.reply(["second": Data([2])])
        }

        #expect(answers.withLock { $0 } == expected)
    }

    @Test func aMessageReleasedUnansweredIsAnsweredWithNothing() {
        let answers = Mutex<[[String: Data]]>([])
        let expected = [[String: Data]()]

        do {
            _ = WatchMessage(contents: ["id": Data()]) { answer in answers.withLock { $0.append(answer) } }
        }

        #expect(answers.withLock { $0 } == expected)
    }

    @Test func aRequestIsToldByItsKey() {
        #expect(PressureReportRequest.isRequest(PressureReportRequest.message))
        #expect(!PressureReportRequest.isRequest([:]))
        #expect(!PressureReportRequest.isRequest(["pressure": Data()]))
    }
}
