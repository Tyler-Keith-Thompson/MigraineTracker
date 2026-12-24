import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import Logging
import Mockable
import RESTServiceURLSession
import Synchronization
@testable import TelemetryExport
import Testing
import URLMacro

// The real service and RESTService client over a mocked transport. Retries wait on a TestClock,
// advanced past the longest wait once the client sleeps.
@Suite(.timeLimit(.minutes(1)))
struct AxiomOTLPServiceTests {
    @Test(arguments: [
        (OTLPSignal.traces, "/v1/traces", "X-Axiom-Dataset", "headfront-traces"),
        (.metrics, "/v1/metrics", "X-Axiom-Metrics-Dataset", "headfront-metrics")
    ])
    func aRequestIsPostedAsProtobufToItsEndpointAndDatasetWithTheTokenAsABearer(
        signal: OTLPSignal,
        path: String,
        field: String,
        dataset: String
    ) async throws {
        try await withTestContainer {
            let sentRequest = Mutex<HTTPRequest?>(nil)
            let sentBody = Mutex<Data?>(nil)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { request, body in
                sentRequest.withLock { $0 = request }
                sentBody.withLock { $0 = body }
                return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://api.axiom.co/v1/traces"))
            }
            Container.otlpTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            Container.axiomOTLPService.useProduction()
            let otlp = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
            let expectedBody = Data([0x0A, 0x02, 0x0A, 0x00])
            let datasetField = try #require(HTTPField.Name(field))
            let sut = Container.axiomOTLPService()

            try await sut.export(expectedBody, signal: signal, to: otlp).execute()

            let request = try #require(sentRequest.withLock { $0 })
            #expect(request.method == .post)
            #expect(request.scheme == "https")
            #expect(request.authority == "api.axiom.co")
            #expect(request.path == path)
            #expect(request.headerFields[.authorization] == "Bearer xaat-0123")
            #expect(request.headerFields[.contentType] == "application/x-protobuf")
            #expect(request.headerFields[datasetField] == dataset)
            #expect(request.headerFields[.acceptLanguage] == "en")
            #expect(sentBody.withLock { $0 } == expectedBody)
        }
    }

    @Test func eachSignalNamesItsOwnDatasetAlone() async throws {
        try await withTestContainer {
            let sentRequests = Mutex<[HTTPRequest]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { request, _ in
                sentRequests.withLock { $0.append(request) }
                return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://api.axiom.co/v1/traces"))
            }
            Container.otlpTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            Container.axiomOTLPService.useProduction()
            let otlp = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
            let traces = try #require(HTTPField.Name("X-Axiom-Dataset"))
            let metrics = try #require(HTTPField.Name("X-Axiom-Metrics-Dataset"))
            let sut = Container.axiomOTLPService()

            try await sut.export(Data(), signal: .traces, to: otlp).execute()
            try await sut.export(Data(), signal: .metrics, to: otlp).execute()

            let requests = sentRequests.withLock { $0 }
            #expect(requests.count == 2)
            #expect(requests.first?.headerFields[metrics] == nil)
            #expect(requests.last?.headerFields[traces] == nil)
        }
    }

    @Test(arguments: [OTLPFailure.unavailable, .tooManyRequests])
    func aBusyAnswerIsWaitedOutAndTheRequestPostedAgain(failure: OTLPFailure) async throws {
        try await withTestContainer {
            let attempts = Mutex(0)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                return try failure.answer(attempt: attempt)
            }
            let clock = TestClock<Duration>()
            Container.otlpTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(clock) }
            Container.axiomOTLPService.useProduction()
            let otlp = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
            let sut = Container.axiomOTLPService()
            let returned = Mutex(false)

            let sending = Task {
                try await sut.export(Data([1]), signal: .traces, to: otlp).execute()
                returned.withLock { $0 = true }
            }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            let returnedWhileWaiting = returned.withLock { $0 }
            await clock.advance(by: .seconds(120))
            try await sending.value

            #expect(returnedWhileWaiting == false)
            verify(transport).send(.any, body: .any).called(2)
        }
    }

    @Test func aBusyAnswerAskingForTwoMinutesIsWaitedOutAndTheRequestPostedAgain() async throws {
        try await withTestContainer {
            let url = #URL("https://api.axiom.co/v1/traces")
            let attempts = Mutex(0)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                let busy = HTTPResponse(status: .tooManyRequests, headerFields: [.retryAfter: "120"])
                return RESTServiceResponse(data: Data(), response: attempt == 1 ? busy : HTTPResponse(status: .ok), url: url)
            }
            let clock = TestClock<Duration>()
            Container.otlpTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(clock) }
            Container.axiomOTLPService.useProduction()
            let otlp = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
            let sut = Container.axiomOTLPService()

            let sending = Task { try await sut.export(Data([1]), signal: .traces, to: otlp).execute() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            await clock.advance(by: .seconds(120))
            try await sending.value

            verify(transport).send(.any, body: .any).called(2)
        }
    }

    @Test func aBusyAnswerAskingForMoreThanTwoMinutesIsThrownWithoutPostingAgain() async throws {
        try await withTestContainer {
            let url = #URL("https://api.axiom.co/v1/traces")
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(data: Data(), response: HTTPResponse(status: .tooManyRequests, headerFields: [.retryAfter: "121"]), url: url)
            )
            Container.otlpTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            Container.axiomOTLPService.useProduction()
            let otlp = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
            let sut = Container.axiomOTLPService()

            await #expect(throws: (any Error).self) { try await sut.export(Data([1]), signal: .traces, to: otlp).execute() }

            verify(transport).send(.any, body: .any).called(.once)
        }
    }

    @Test(arguments: [OTLPFailure.noNetwork, .timedOut, .connectionLost])
    func aRequestThatDidntArriveIsPostedOnceMore(failure: OTLPFailure) async throws {
        try await withTestContainer {
            let attempts = Mutex(0)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                return try failure.answer(attempt: attempt)
            }
            let clock = TestClock<Duration>()
            Container.otlpTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(clock) }
            Container.axiomOTLPService.useProduction()
            let otlp = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
            let sut = Container.axiomOTLPService()

            let sending = Task { try await sut.export(Data([1]), signal: .metrics, to: otlp).execute() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            await clock.advance(by: .seconds(120))
            try await sending.value

            verify(transport).send(.any, body: .any).called(2)
        }
    }

    @Test(arguments: [OTLPFailure.noNetwork, .timedOut, .connectionLost])
    func aRequestThatTwiceDidntArriveThrowsTheTransportsFailure(failure: OTLPFailure) async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in try failure.answer(attempt: 1) }
            let clock = TestClock<Duration>()
            Container.otlpTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(clock) }
            Container.axiomOTLPService.useProduction()
            let otlp = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
            let sut = Container.axiomOTLPService()

            let sending = Task { try await sut.export(Data([1]), signal: .traces, to: otlp).execute() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            await clock.advance(by: .seconds(120))
            let actual = await sending.result

            #expect(throws: RESTServiceError.self) { try actual.get() }
            verify(transport).send(.any, body: .any).called(2)
        }
    }

    @Test(arguments: [HTTPResponse.Status.badRequest, .unauthorized, .forbidden, .notFound, .contentTooLarge, .internalServerError, .badGateway])
    func aRefusalOrAFailureIsPostedOnceAndThrown(status: HTTPResponse.Status) async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(data: Data(), response: HTTPResponse(status: status), url: #URL("https://api.axiom.co/v1/traces"))
            )
            Container.otlpTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            Container.axiomOTLPService.useProduction()
            let otlp = try AxiomOTLP(token: "xaat-0123", tracesDataset: "headfront-traces", metricsDataset: "headfront-metrics")
            let sut = Container.axiomOTLPService()

            await #expect(throws: (any Error).self) { try await sut.export(Data([1]), signal: .traces, to: otlp).execute() }

            verify(transport).send(.any, body: .any).called(.once)
        }
    }
}

/// A failure the service waits out or tries once more.
enum OTLPFailure: String, CustomTestStringConvertible, Sendable {
    case noNetwork, timedOut, connectionLost, unavailable, tooManyRequests

    var testDescription: String { rawValue }

    /// The transport's answer to attempt `attempt`, from 1: this failure first, then 200.
    func answer(attempt: Int) throws -> RESTServiceResponse {
        let url = #URL("https://api.axiom.co/v1/traces")
        guard attempt == 1 else {
            return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: url)
        }
        switch self {
        case .noNetwork: throw TransportFailure.notSent
        case .timedOut: throw TransportFailure.timedOut
        case .connectionLost: throw TransportFailure.connectionLost
        case .unavailable: return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .serviceUnavailable), url: url)
        case .tooManyRequests: return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .tooManyRequests), url: url)
        }
    }
}
