import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import Logging
import Mockable
@testable import RemoteLogging
import RESTServiceURLSession
import Synchronization
import Testing
import URLMacro

// The real service and RESTService client over a mocked transport. Retries wait on a TestClock,
// advanced past the longest wait once the client sleeps. 1_797_465_600 is 2026-12-17T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct AxiomIngestServiceTests {
    @Test func aBatchIsPostedAsAJSONArrayToTheDatasetWithTheTokenAsABearer() async throws {
        try await withTestContainer {
            let sentRequest = Mutex<HTTPRequest?>(nil)
            let sentBody = Mutex<Data?>(nil)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { request, body in
                sentRequest.withLock { $0 = request }
                sentBody.withLock { $0 = body }
                return RESTServiceResponse(
                    data: Data(),
                    response: HTTPResponse(status: .ok),
                    url: #URL("https://api.axiom.co/v1/datasets/headfront/ingest")
                )
            }
            Container.axiomTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            Container.axiomIngestService.useProduction()
            let ingest = try AxiomIngest(token: "xaat-0123", dataset: "headfront")
            let entries = [
                RemoteLogEntry(
                    date: Date(timeIntervalSince1970: 1_797_465_600.25),
                    level: .error,
                    subsystem: "CloudSync",
                    category: "DeviceSync",
                    message: "A pass failed: <private>",
                    context: RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
                )
            ]
            let expectedBody: Any = [[
                "_time": "2026-12-17T00:00:00.250Z",
                "level": "error",
                "subsystem": "CloudSync",
                "category": "DeviceSync",
                "message": "A pass failed: <private>",
                "appVersion": "1.0 (42)",
                "osVersion": "iOS 26.2",
                "deviceFamily": "iPhone"
            ]]
            let sut = Container.axiomIngestService()

            try await sut.ingest(entries, into: ingest).execute()

            let request = try #require(sentRequest.withLock { $0 })
            let body = try #require(sentBody.withLock { $0 })
            let actualBody = try JSONSerialization.jsonObject(with: body)
            #expect(request.method == .post)
            #expect(request.scheme == "https")
            #expect(request.authority == "api.axiom.co")
            #expect(request.path == "/v1/datasets/headfront/ingest")
            #expect(request.headerFields[.authorization] == "Bearer xaat-0123")
            #expect(request.headerFields[.contentType]?.hasPrefix("application/json") == true)
            #expect(request.headerFields[.acceptLanguage] == "en")
            #expect((actualBody as? NSArray) == (expectedBody as? NSArray))
        }
    }

    @Test(arguments: [TransientFailure.unavailable, .tooManyRequests])
    func aBusyAnswerIsWaitedOutAndTheBatchPostedAgain(failure: TransientFailure) async throws {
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
            Container.axiomTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(clock) }
            Container.axiomIngestService.useProduction()
            let ingest = try AxiomIngest(token: "xaat-0123", dataset: "headfront")
            let entries = [RemoteLogEntry.fixture]
            let sut = Container.axiomIngestService()
            let returned = Mutex(false)

            let sending = Task {
                try await sut.ingest(entries, into: ingest).execute()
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

    @Test(arguments: [TransientFailure.noNetwork, .timedOut, .connectionLost])
    func aBatchThatDidntArriveIsPostedOnceMore(failure: TransientFailure) async throws {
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
            Container.axiomTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(clock) }
            Container.axiomIngestService.useProduction()
            let ingest = try AxiomIngest(token: "xaat-0123", dataset: "headfront")
            let sut = Container.axiomIngestService()

            let sending = Task { try await sut.ingest([RemoteLogEntry.fixture], into: ingest).execute() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            await clock.advance(by: .seconds(120))
            try await sending.value

            verify(transport).send(.any, body: .any).called(2)
        }
    }

    @Test(arguments: [TransientFailure.noNetwork, .timedOut])
    func aBatchThatTwiceDidntArriveThrowsTheTransportsFailure(failure: TransientFailure) async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in try failure.answer(attempt: 1) }
            let clock = TestClock<Duration>()
            Container.axiomTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(clock) }
            Container.axiomIngestService.useProduction()
            let ingest = try AxiomIngest(token: "xaat-0123", dataset: "headfront")
            let sut = Container.axiomIngestService()

            let sending = Task { try await sut.ingest([RemoteLogEntry.fixture], into: ingest).execute() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            await clock.advance(by: .seconds(120))
            let actual = await sending.result

            #expect(throws: RESTServiceError.self) { try actual.get() }
            verify(transport).send(.any, body: .any).called(2)
        }
    }

    @Test(arguments: [HTTPResponse.Status.badRequest, .unauthorized, .forbidden, .notFound, .internalServerError, .badGateway])
    func aRefusalOrAFailureIsPostedOnceAndThrown(status: HTTPResponse.Status) async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(),
                    response: HTTPResponse(status: status),
                    url: #URL("https://api.axiom.co/v1/datasets/headfront/ingest")
                )
            )
            Container.axiomTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            Container.axiomIngestService.useProduction()
            let ingest = try AxiomIngest(token: "xaat-0123", dataset: "headfront")
            let sut = Container.axiomIngestService()

            await #expect(throws: (any Error).self) { try await sut.ingest([RemoteLogEntry.fixture], into: ingest).execute() }

            verify(transport).send(.any, body: .any).called(.once)
        }
    }
}

/// A failure the service waits out or tries once more.
enum TransientFailure: String, CustomTestStringConvertible, Sendable {
    case noNetwork, timedOut, connectionLost, unavailable, tooManyRequests

    var testDescription: String { rawValue }

    /// The transport's answer to attempt `attempt`, from 1: this failure first, then 200.
    func answer(attempt: Int) throws -> RESTServiceResponse {
        let url = #URL("https://api.axiom.co/v1/datasets/headfront/ingest")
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

extension RemoteLogEntry {
    /// An error CloudSync logged on an iPhone.
    static let fixture = RemoteLogEntry(
        date: Date(timeIntervalSince1970: 1_797_465_600),
        level: .error,
        subsystem: "CloudSync",
        category: "DeviceSync",
        message: "A pass failed: <private>",
        context: RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
    )
}
