import Afluent
import BarometerService
import MigraineLog

// Apart from MigraineRiskService.swift, which holds the work itself, to keep it under the length limit.
extension _MigraineRiskService {
    func lastRisk(of kind: PainKind.Category) -> WorkedOutRisk? {
        lastRisks[kind]
    }

    func run(after stored: SubjectSubscription<[PressureReading]>) async {
        await assess()
        do {
            for try await _ in AsyncIteratorSequence(stored) {
                await assess()
            }
        } catch {
            Self.logger.debug("Working out the risk after each fill was cancelled")
        }
    }

    /// Works out the risks after every one asked for before them, and tells every subscriber.
    private func assess() async {
        let service = self
        // Only a queue cancelled as a whole throws here, which none is.
        _ = try? await serially { await service.assessAndTell() }
    }
}
