import Afluent
import DependencyInjection

extension Container {
    // Cached: one queue for as long as the app runs, shared by every screen, so a removal the
    // history screen asks for after a save the home screen asked for runs after it, however long
    // HealthKit takes with the save. Afluent's SerialTaskQueue rather than an actor, which would let
    // a second write start while the first awaits HealthKit.
    /// The queue every write to Health runs on, one at a time, in the order they were enqueued.
    ///
    /// A job runs in the queue's own task, made when the queue is first resolved, so it takes the
    /// ``HealthService`` it calls as a value rather than resolving it.
    public static let healthWriteQueue = Factory(scope: .cached) { SerialTaskQueue() }
}
