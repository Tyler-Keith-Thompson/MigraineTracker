import Afluent
import DependencyInjection
import Foundation
import Mockable

// In MigraineLog rather than a module of its own: the kind is the log's, every reader of the
// preference (Home, Settings, the watch's report) already imports the log, and a module for one
// protocol would add a row to the graph and nothing else. Rejected too: PressureUnits, whose
// preferences are about units, which would have to depend on the log for the kind.
/// The kind of pain the person logs most, which the one-tap button logs, kept between launches.
@Mockable
public protocol MainPainKindPreference: Sendable {
    /// The kind the person picked, or ``PainKind/migraine`` when they haven't picked one.
    var kind: PainKind { get }

    /// Whether the person has picked a kind, on this launch or an earlier one, migraine included;
    /// false while ``kind`` is migraine only because nothing was picked.
    var isPicked: Bool { get }

    /// Keeps `kind` as the person's pick, for this launch and the ones after it, and tells every
    /// reader of ``kindUpdates()`` of it.
    ///
    /// - Parameter kind: The kind the one-tap button logs.
    func setKind(_ kind: PainKind)

    /// Each kind the person picks from this call on, as they pick it, until the task reading it is
    /// cancelled.
    ///
    /// Every pick arrives, the same kind picked again included; one made before the call doesn't.
    ///
    /// - Returns: The picks, in the order they were made.
    func kindUpdates() -> AsyncStream<PainKind>
}

// The units' preferences' shape (PressureUnits), written again rather than shared: those keep a
// raw value, this a kind that may carry a name, and a generic over the three would cost more to
// read than these few lines.
struct _MainPainKindPreference: MainPainKindPreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.mainPainKindDefaults) var defaults: UserDefaults
    // Told through a subject rather than by observing the defaults, as the units' preferences do.
    private let picks = PassthroughSubject<PainKind>()

    var kind: PainKind {
        picked ?? .migraine
    }

    var isPicked: Bool {
        picked != nil
    }

    /// The kind kept, or nil before a pick. A value this version can't read, from a later one or
    /// written by hand, counts as no pick.
    private var picked: PainKind? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(PainKind.self, from: $0) }
    }

    func setKind(_ kind: PainKind) {
        // Encoding a kind can't fail: it is strings under fixed keys. Were it to, the pick would
        // still reach this launch's readers, and the next launch would read no pick.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        defaults.set(try? encoder.encode(kind), forKey: Self.key)
        picks.send(kind)
    }

    // The subscription is made here, so it holds every pick from this call on, and read in the
    // reader's own task as it asks for each pick, so the reader's cancellation ends the read.
    func kindUpdates() -> AsyncStream<PainKind> {
        let subscription = picks.makeSubscription()
        return AsyncStream(unfolding: { try? await subscription.next() })
    }

    /// The defaults key the kind is kept under.
    static let key = "mainPainKind"
}

extension Container {
    // Cached, as the units' are: the picks reach their readers only through the one preference's
    // subject.
    /// The person's main kind of pain, which every button that logs with one tap resolves.
    public static let mainPainKindPreference = Factory(scope: .cached) { _MainPainKindPreference() as MainPainKindPreference }

    // A setting rather than an entry, so it sits in the app's standard defaults, unsealed: it says
    // which kind of pain the person has most, which the log's entries say in more detail anyway.
    /// The defaults the main kind preference keeps the person's pick in.
    package static let mainPainKindDefaults = Factory { UserDefaults.standard }
}
