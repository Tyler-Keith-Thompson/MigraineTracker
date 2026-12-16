// AsyncThrowingStream's initializers need `Failure == any Error`, and Afluent's sequences all
// throw `any Error`, so neither can end with a typed BarometerError. This wraps an AsyncStream of
// Results, which keeps AsyncStream's buffering and cancellation and lets `for try await` catch
// BarometerError exhaustively.
/// Pressure readings as they arrive, ending by throwing a ``BarometerError`` when the barometer
/// stops giving them.
///
/// The sequence is lazy: nothing runs until an iteration starts, and each iteration runs its
/// `build` closure anew, so a value can be iterated more than once. Iterating it reads each
/// reading in the order it was yielded, then throws the error the sequence was finished with, then
/// ends.
///
/// ```swift
/// for try await reading in service.readings() {
///     print(reading.pressure)
/// }
/// ```
public struct PressureReadings: AsyncSequence, Sendable {
    public typealias Element = PressureReading
    public typealias Failure = BarometerError

    private let build: @Sendable (Continuation) -> Void

    /// Readings that `build` yields through the continuation it is given.
    ///
    /// - Parameter build: Called at the start of each iteration with the continuation that
    ///   iteration reads from. It yields readings and finishes the sequence, then or later.
    public init(_ build: @escaping @Sendable (Continuation) -> Void) {
        self.build = build
    }

    /// Starts an iteration, which calls the sequence's `build` closure.
    public func makeAsyncIterator() -> Iterator {
        let (stream, continuation) = AsyncStream.makeStream(of: Result<PressureReading, BarometerError>.self)
        build(Continuation(base: continuation))
        return Iterator(base: stream.makeAsyncIterator())
    }
}

extension PressureReadings {
    /// The handle a sequence's `build` closure yields readings and finishes the sequence through.
    public struct Continuation: Sendable {
        fileprivate let base: AsyncStream<Result<PressureReading, BarometerError>>.Continuation

        /// Hands `reading` to the iteration; does nothing once the sequence has finished.
        ///
        /// - Parameter reading: The next reading.
        public func yield(_ reading: PressureReading) {
            base.yield(.success(reading))
        }

        /// Ends the sequence, by throwing `error` after the readings already yielded, or with no
        /// error when it is `nil`. Readings yielded later are dropped.
        ///
        /// - Parameter error: The error the iteration throws, or `nil` to end it without one.
        public func finish(throwing error: BarometerError? = nil) {
            if let error {
                base.yield(.failure(error))
            }
            base.finish()
        }

        /// Runs `action` once, when the sequence finishes or its iteration is cancelled or dropped.
        ///
        /// - Parameter action: The work that stops whatever yields the readings.
        func onTermination(_ action: @escaping @Sendable () -> Void) {
            base.onTermination = { _ in action() }
        }
    }

    /// Reads one iteration of the sequence.
    public struct Iterator: AsyncIteratorProtocol {
        fileprivate var base: AsyncStream<Result<PressureReading, BarometerError>>.Iterator
        // Set once the error is thrown: a reading another thread yields between `finish`'s two
        // steps must not come after it.
        private var finished = false

        fileprivate init(base: AsyncStream<Result<PressureReading, BarometerError>>.Iterator) {
            self.base = base
        }

        /// The next reading, waiting for one if none is ready.
        ///
        /// - Parameter actor: The actor the caller runs on, if any.
        /// - Returns: The next reading, or `nil` once the sequence has finished or the task is
        ///   cancelled.
        /// - Throws: The ``BarometerError`` the sequence was finished with, once, after every
        ///   reading yielded before it.
        public mutating func next(
            isolation actor: isolated (any Actor)? = #isolation
        ) async throws(BarometerError) -> PressureReading? {
            guard !finished, let result = await base.next(isolation: actor) else {
                return nil
            }
            switch result {
            case .success(let reading):
                return reading
            case .failure(let error):
                finished = true
                throw error
            }
        }

        /// The next reading, waiting for one if none is ready.
        ///
        /// - Returns: The next reading, or `nil` once the sequence has finished or the task is
        ///   cancelled.
        /// - Throws: The ``BarometerError`` the sequence was finished with, once, after every
        ///   reading yielded before it.
        public mutating func next() async throws(BarometerError) -> PressureReading? {
            try await next(isolation: nil)
        }
    }
}
