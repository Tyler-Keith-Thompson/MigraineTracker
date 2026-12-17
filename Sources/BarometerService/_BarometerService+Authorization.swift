import Afluent

// Apart from BarometerService.swift so the planted bugs there, which pick their text by how often it
// occurs in that file, keep counting the same occurrences.
extension _BarometerService {
    var authorizationStatus: MotionAuthorizationStatus {
        altimeter.authorizationStatus
    }

    func requestAuthorization() -> any AsynchronousUnitOfWork<MotionAuthorizationStatus> {
        let altimeter = altimeter
        // The readings already start the barometer, which asks, and stop it when their iteration
        // ends; the first reading is how the request knows the person said yes.
        let readings = readings()
        return DeferredTask {
            let current = altimeter.authorizationStatus
            // Once the person has answered, starting the barometer asks nothing, so their answer
            // stands.
            guard current == .notDetermined else { return current }
            let refused: Bool
            do throws(BarometerError) {
                for try await _ in readings {
                    break
                }
                refused = false
            } catch {
                // A refusal is an answer, which the status read below gives; a device with no
                // barometer has nothing to ask for.
                guard error == .notAuthorized else { throw error }
                refused = true
            }
            // A cancelled iteration ends without a reading, and what this returns then never
            // reaches the caller: Afluent's operation() throws CancellationError after a cancelled
            // body.
            let answer = altimeter.authorizationStatus
            // Core Motion can refuse while its status still reads undecided, and then never asks;
            // calling that undecided would offer a question that can't be asked, so it's a no.
            return refused && answer == .notDetermined ? .denied : answer
        }
    }
}
