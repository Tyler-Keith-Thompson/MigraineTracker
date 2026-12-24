// How WatchConnectivity's refusal of a context is sorted: no watch to read it apart from every other
// failure. The codes are written out in the module, so the Mac tests the sorting; where
// WatchConnectivity exists, the last tests check them against WCError's own.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import WatchTransfer
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

@Suite
struct WatchSessionErrorContextRefusalTests {
    @Test func noWatchPairedIsCounterpartUnavailable() {
        let error = NSError(domain: "WCErrorDomain", code: 7005)
        let expected = WatchSessionError.counterpartUnavailable

        let actual = WatchSessionError(contextRefusal: error)

        #expect(actual == expected)
    }

    @Test func noWatchAppInstalledIsCounterpartUnavailable() {
        let error = NSError(domain: "WCErrorDomain", code: 7006)
        let expected = WatchSessionError.counterpartUnavailable

        let actual = WatchSessionError(contextRefusal: error)

        #expect(actual == expected)
    }

    // 7004 is sessionNotActivated, 7007 notReachable: the codes either side of the two above.
    @Test(arguments: [7004, 7007, 7014, 0])
    func anyOtherWatchConnectivityCodeIsContextNotUpdated(code: Int) {
        let error = NSError(domain: "WCErrorDomain", code: code)
        let expected = WatchSessionError.contextNotUpdated

        let actual = WatchSessionError(contextRefusal: error)

        #expect(actual == expected)
    }

    @Test(arguments: [7005, 7006])
    func aWatchCodeInAnotherDomainIsContextNotUpdated(code: Int) {
        let error = NSError(domain: NSCocoaErrorDomain, code: code)
        let expected = WatchSessionError.contextNotUpdated

        let actual = WatchSessionError(contextRefusal: error)

        #expect(actual == expected)
    }

    @Test func anErrorOfAnotherShapeIsContextNotUpdated() {
        let error = CancellationError()
        let expected = WatchSessionError.contextNotUpdated

        let actual = WatchSessionError(contextRefusal: error)

        #expect(actual == expected)
    }

    // Draws the domain from WatchConnectivity's and two others, and the code near the two that mean
    // no watch, so both answers come up often. A failure replays from the seed in its message.
    @Test("Any refusal sorts as a naive reference does", .tags(.randomized))
    func anyRefusalSortsAsANaiveReferenceDoes() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let domains = ["WCErrorDomain", NSCocoaErrorDomain, NSPOSIXErrorDomain]
            let domain = domains[generator.integer(in: 0 ... domains.count - 1)]
            let code = generator.integer(in: 7_000 ... 7_020)
            let error = NSError(domain: domain, code: code)
            let noWatch = domain == "WCErrorDomain" && [7_005, 7_006].contains(code)
            let expected: WatchSessionError = noWatch ? .counterpartUnavailable : .contextNotUpdated

            let actual = WatchSessionError(contextRefusal: error)

            #expect(actual == expected, "seed \(seed)")
        }
    }

    #if canImport(WatchConnectivity)
    @Test func watchConnectivitysDeviceNotPairedIsCounterpartUnavailable() {
        let error = WCError(.deviceNotPaired)
        let expected = WatchSessionError.counterpartUnavailable

        let actual = WatchSessionError(contextRefusal: error)

        #expect(actual == expected)
    }

    @Test func watchConnectivitysWatchAppNotInstalledIsCounterpartUnavailable() {
        let error = WCError(.watchAppNotInstalled)
        let expected = WatchSessionError.counterpartUnavailable

        let actual = WatchSessionError(contextRefusal: error)

        #expect(actual == expected)
    }

    @Test func watchConnectivitysOtherRefusalsAreContextNotUpdated() {
        let errors = [WCError(.sessionNotActivated), WCError(.payloadTooLarge), WCError(.genericError)]
        let expected = [WatchSessionError](repeating: .contextNotUpdated, count: errors.count)

        let actual = errors.map { WatchSessionError(contextRefusal: $0) }

        #expect(actual == expected)
    }
    #endif
}
