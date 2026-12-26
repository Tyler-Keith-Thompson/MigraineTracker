import Foundation
import Testing
import WatchTransfer
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

// How WatchConnectivity's failure of a message is sorted: the other device out of reach apart from
// every other failure.
@Suite
struct WatchSessionErrorMessageFailureTests {
    @Test func aDeviceOutOfReachIsUnreachable() {
        let actual = WatchSessionError(messageFailure: NSError(domain: "WCErrorDomain", code: 7007))

        #expect(actual == .unreachable)
    }

    // 7012 is messageReplyTimedOut, 7014 deliveryFailed; 7006 and 7008 the codes either side.
    @Test(arguments: [7006, 7008, 7012, 7014, 0])
    func anyOtherWatchConnectivityCodeIsMessageNotAnswered(code: Int) {
        let actual = WatchSessionError(messageFailure: NSError(domain: "WCErrorDomain", code: code))

        #expect(actual == .messageNotAnswered)
    }

    @Test func theCodeInAnotherDomainIsMessageNotAnswered() {
        let actual = WatchSessionError(messageFailure: NSError(domain: NSCocoaErrorDomain, code: 7007))

        #expect(actual == .messageNotAnswered)
    }

    #if canImport(WatchConnectivity)
    @Test func watchConnectivitysNotReachableIsUnreachable() {
        let actual = WatchSessionError(messageFailure: WCError(.notReachable))

        #expect(actual == .unreachable)
    }
    #endif
}
