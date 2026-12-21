/// One line of an episode's card: the words it shows, and the words VoiceOver says for it, with
/// signs and abbreviations spelled out.
struct CardLine: Hashable {
    /// The words the card shows: "Before: temperature −22 °F (6 h)".
    let text: String
    /// The words VoiceOver says: "Before: temperature minus 22 degrees Fahrenheit over 6 hours".
    let spoken: String
}
