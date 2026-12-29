// A reference held in a view's @State rather than a value set as the inputs change: the first drawing
// already has it, and what is shown stays a function of the inputs, as there is no second state that
// could fall behind them. It belongs to one view and goes with it. Rejected: `.onChange`, which draws
// once without the value, and computing it in each body, which a finger on a chart asks for at every
// moment it crosses.
/// The last value worked out from an input, given again until the input changes, for a view whose body
/// runs more often than what it draws from changes.
package final class Remembered<Input: Equatable, Output> {
    private var last: (input: Input, output: Output)?

    /// Nothing worked out yet.
    package init() { }

    /// What `work` makes of `input`: the last one again when `input` equals the last, without running it.
    package func output(of input: Input, _ work: (Input) -> Output) -> Output {
        if let last, last.input == input { return last.output }
        let output = work(input)
        last = (input, output)
        return output
    }
}
