// Benjamini-Hochberg rather than Bonferroni: Bonferroni holds the chance of even one pattern by
// chance to 10%, which with a few dozen episodes would hide nearly everything; this holds the share
// of the patterns shown that are chance to 10% on average, which is what a person reading a list of
// them needs. It holds for independent tests and for positively dependent ones, as the weather's
// events are.
/// The Benjamini-Hochberg procedure: which of several tests to call discoveries, so the expected
/// share of discoveries that are false stays at or below a rate.
enum BenjaminiHochberg {
    /// Whether each p-value in `pValues` is a discovery at the false discovery rate `rate`: the `k`
    /// smallest are, for the largest `k` whose `k`th smallest is at most `k / m · rate` of `m` tests.
    ///
    /// - Complexity: O(*m* log *m*) for *m* tests.
    static func discoveries(in pValues: [Double], rate: Double) -> [Bool] {
        let order = pValues.indices.sorted { pValues[$0] < pValues[$1] }
        let count = Double(pValues.count)
        let passing = order.indices.last { rank in pValues[order[rank]] <= Double(rank + 1) / count * rate }
        var discoveries = Array(repeating: false, count: pValues.count)
        if let passing {
            for index in order[...passing] {
                discoveries[index] = true
            }
        }
        return discoveries
    }
}
