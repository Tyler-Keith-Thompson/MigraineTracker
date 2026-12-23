#if canImport(Sentry)
    @testable import CrashReporting
    import Foundation
    import Sentry
    import Testing

    // Hand-worked cases on the SDK's own Event, made without starting the SDK; the property test in
    // EventScrubberPropertyTests.swift draws events at random.
    @Suite("CrashReporting: what a report keeps")
    struct EventScrubberTests {
        @Test func aReportKeepsItsStackReleaseAndTheAppSystemAndDeviceFamily() throws {
            let event = Event(level: .fatal)
            event.releaseName = "io.github.example.app@1.2+34"
            event.dist = "34"
            event.environment = "release"
            event.platform = "cocoa"
            let frame = Frame()
            frame.function = "crash()"
            frame.instructionAddress = "0x1000"
            let exception = Exception(value: "Fatal error", type: "EXC_BREAKPOINT")
            exception.stacktrace = SentryStacktrace(frames: [frame], registers: ["pc": "0x1000"])
            event.exceptions = [exception]
            let thread = SentryThread(threadId: 0)
            thread.name = "main"
            thread.stacktrace = SentryStacktrace(frames: [frame], registers: [:])
            event.threads = [thread]
            event.debugMeta = [DebugMeta()]
            event.context = [
                "app": ["app_version": "1.2", "app_build": "34", "device_app_hash": "abc"],
                "os": ["name": "iOS", "version": "26.2", "rooted": false],
                "device": ["family": "iOS", "model": "iPhone17,1", "free_storage": 100]
            ]
            let expectedContexts: NSDictionary = [
                "app": ["app_version": "1.2", "app_build": "34"],
                "os": ["name": "iOS", "version": "26.2"],
                "device": ["family": "iOS"]
            ]

            let actual = EventScrubber.scrub(event)

            #expect(actual.level == .fatal)
            #expect(actual.releaseName == "io.github.example.app@1.2+34")
            #expect(actual.dist == "34")
            #expect(actual.environment == "release")
            #expect(actual.platform == "cocoa")
            #expect(actual.exceptions?.first?.value == "Fatal error")
            #expect(actual.exceptions?.first?.type == "EXC_BREAKPOINT")
            #expect(actual.exceptions?.first?.stacktrace?.frames.first?.function == "crash()")
            #expect(actual.threads?.first?.name == "main")
            #expect(actual.threads?.first?.stacktrace?.frames.first?.instructionAddress == "0x1000")
            #expect(actual.debugMeta?.count == 1)
            #expect(actual.context.map { $0 as NSDictionary } == expectedContexts)
        }

        @Test func aReportDropsTheRequestUserBreadcrumbsExtraTagsAndTheRest() {
            let event = Event(level: .error)
            event.message = SentryMessage(formatted: "at 40.71, -74.01")
            event.error = NSError(domain: "Location", code: 1)
            let request = SentryRequest()
            request.url = "https://api.open-meteo.com/v1/forecast?latitude=40.71"
            event.request = request
            event.user = User(userId: "person")
            event.breadcrumbs = [Breadcrumb(level: .info, category: "navigation")]
            event.extra = ["latitude": 40.71]
            event.tags = ["screen": "Home"]
            event.modules = ["Sentry": "9.38.0"]
            event.fingerprint = ["fingerprint"]
            event.transaction = "Home"
            event.logger = "logger"
            event.serverName = "A person's iPhone"

            let actual = EventScrubber.scrub(event)

            #expect(actual.message == nil)
            #expect(actual.error == nil)
            #expect(actual.request == nil)
            #expect(actual.user == nil)
            #expect(actual.breadcrumbs == nil)
            #expect(actual.extra == nil)
            #expect(actual.tags == nil)
            #expect(actual.modules == nil)
            #expect(actual.fingerprint == nil)
            #expect(actual.transaction == nil)
            #expect(actual.logger == nil)
            #expect(actual.serverName == nil)
        }

        @Test func everyOtherContextIsDroppedAndNoContextsLeftReadsAsNone() {
            let event = Event(level: .error)
            event.context = [
                "user info": ["NSErrorFailingURLStringKey": "https://api.open-meteo.com/v1/forecast?latitude=40.71"],
                "culture": ["locale": "en_US", "timezone": "America/New_York"],
                "device": ["model": "iPhone17,1"]
            ]

            let actual = EventScrubber.scrub(event)

            #expect(actual.context == nil)
        }

        @Test func anExceptionsMechanismKeepsItsTypeAndLosesItsDataDescriptionAndLink() {
            let event = Event(level: .error)
            let exception = Exception(value: "Code: -1009", type: "NSURLErrorDomain")
            let mechanism = Mechanism(type: "NSError")
            mechanism.data = ["NSErrorFailingURLStringKey": "https://api.open-meteo.com/v1/forecast?latitude=40.71"]
            mechanism.desc = "Error Domain=NSURLErrorDomain Code=-1009 UserInfo={latitude=40.71}"
            mechanism.helpLink = "https://example.invalid"
            exception.mechanism = mechanism
            event.exceptions = [exception]

            let actual = EventScrubber.scrub(event).exceptions?.first?.mechanism

            #expect(actual?.type == "NSError")
            #expect(actual?.data == nil)
            #expect(actual?.desc == nil)
            #expect(actual?.helpLink == nil)
        }

        @Test func aFrameLosesItsVariablesAndSourceLinesEverywhereItAppears() {
            let event = Event(level: .error)
            func frame() -> Frame {
                let frame = Frame()
                frame.function = "load()"
                frame.vars = ["latitude": 40.71]
                frame.contextLine = "let latitude = 40.71"
                frame.preContext = ["// before"]
                frame.postContext = ["// after"]
                return frame
            }
            let exception = Exception(value: "value", type: "type")
            exception.stacktrace = SentryStacktrace(frames: [frame()], registers: [:])
            event.exceptions = [exception]
            let thread = SentryThread(threadId: 1)
            thread.stacktrace = SentryStacktrace(frames: [frame()], registers: [:])
            event.threads = [thread]
            event.stacktrace = SentryStacktrace(frames: [frame()], registers: [:])

            let actual = EventScrubber.scrub(event)

            let frames = (actual.exceptions ?? []).compactMap(\.stacktrace)
                + (actual.threads ?? []).compactMap(\.stacktrace)
                + [actual.stacktrace].compactMap(\.self)
            #expect(frames.count == 3)
            for stacktrace in frames {
                let scrubbed = stacktrace.frames[0]
                #expect(scrubbed.function == "load()")
                #expect(scrubbed.vars == nil)
                #expect(scrubbed.contextLine == nil)
                #expect(scrubbed.preContext == nil)
                #expect(scrubbed.postContext == nil)
            }
        }

        @Test func anEventWithNothingToDropComesBackAsItWas() {
            let event = Event(level: .warning)

            let actual = EventScrubber.scrub(event)

            #expect(actual === event)
            #expect(actual.context == nil)
            #expect(actual.exceptions == nil)
            #expect(actual.threads == nil)
        }
    }
#endif
