import Afluent
import DependencyInjection
import os
import RiskQuestionModule

// A factory of this module's own for a seam another module makes: the handler that keeps an answer
// is the risk service's (Container.riskQuestionAnswerHandler), which this module, built for the watch
// too, can't import, so the iPhone app registers it here as it launches. Until then an answer is
// dropped, as NullDestination drops usage analytics. Rejected: a linked factory (@LazyRegister),
// which every program linking this module, the watch app and its widget included, would have to
// register; and the risk service importing this module to register itself.
extension Container {
    /// What the iPhone does with an answer to a question about the risk given on the watch: by
    /// default, drops it, logged; the iPhone app registers the risk service's handler, which acts on
    /// it as on an answer given on the iPhone.
    public static let watchRiskQuestionAnswerHandler = Factory {
        NullRiskQuestionAnswerHandler() as RiskQuestionAnswerHandler
    }
}

/// A handler that keeps no answer: the default until an app registers one that does.
struct NullRiskQuestionAnswerHandler: RiskQuestionAnswerHandler {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "NullRiskQuestionAnswerHandler")

    func handle(_ answer: RiskQuestionAnswer) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask {
            Self.logger.error("An answer from the watch was dropped: no handler is registered")
        }
    }
}
