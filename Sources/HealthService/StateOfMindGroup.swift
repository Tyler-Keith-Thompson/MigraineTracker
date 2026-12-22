// Groups of labels rather than a feature a label: Health has thirty-eight labels and eighteen
// associations, most logged rarely, and the literature names a few states before attacks: stress
// and anxiety, anger, low mood and exhaustion, and the relief after stress (the "let-down"
// migraine), and work and health as what weighs on the person. Each a part of one State of Mind
// log rather than a kind of its own, so a log read is read whole: a group can't go missing on its
// own while the log it belongs to was read. Rejected: a feature a label (the width would follow the
// vocabulary), the valence alone (a stressed and a sad log can share it).
/// A group of the labels or associations a State of Mind log can carry.
public enum StateOfMindGroup: String, CaseIterable, Hashable, Sendable {
    /// A tense label: stressed, anxious, worried, overwhelmed or scared.
    case tense
    /// An irritable label: angry, annoyed, irritated or frustrated.
    case irritable
    /// A low label: sad, drained, discouraged, hopeless, lonely or disappointed.
    case low
    /// A relaxed label: calm, peaceful, relieved or content.
    case relaxed
    /// About work: work, tasks, money or education.
    case aboutWork
    /// About health.
    case aboutHealth
}
