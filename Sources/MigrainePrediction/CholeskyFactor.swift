// Hand-written rather than from a package: Accelerate's LAPACK isn't on every platform the module
// builds for and gives no promise of the same bits on each, and a numeric package for one
// decomposition of a matrix a few hundred wide would pull in far more than it needs. The order of
// every sum is fixed, so the factor is the same bits on every device.
/// The Cholesky factor *L* of a symmetric positive definite matrix *A* = *L* *L*ᵀ, lower triangular,
/// kept packed by rows: *L*₀₀, *L*₁₀, *L*₁₁, *L*₂₀, and so on.
struct CholeskyFactor: Hashable, Sendable {
    /// The matrix's width.
    let dimension: Int
    /// The factor's lower triangle, by rows: dimension · (dimension + 1) / 2 numbers.
    let packed: [Double]

    /// A factor of `packed` numbers, as a stored model holds it.
    init(dimension: Int, packed: [Double]) {
        self.dimension = dimension
        self.packed = packed
    }

    // Every pivot is at least the matrix's smallest eigenvalue, and the matrices factored here are
    // a sum of outer products plus a diagonal of prior precisions of 0.01 or more, so every pivot
    // is 0.01 or more; rounding errors are near 1e-16 of the largest entry, under 1e-8 for a year of
    // hours, so the square root never sees a number at or below 0.
    /// The factor of the `dimension` by `dimension` symmetric matrix `matrix`, by rows; only its
    /// lower triangle is read.
    ///
    /// - Complexity: O(*d*³) for the dimension *d*.
    init(decomposing matrix: [Double], dimension: Int) {
        var factor = [Double](repeating: 0, count: dimension * (dimension + 1) / 2)
        factor.withUnsafeMutableBufferPointer { factor in
            matrix.withUnsafeBufferPointer { matrix in
                for row in 0 ..< dimension {
                    let rowStart = row * (row + 1) / 2
                    for column in 0 ... row {
                        let columnStart = column * (column + 1) / 2
                        var sum = matrix[row * dimension + column]
                        for inner in 0 ..< column {
                            sum -= factor[rowStart + inner] * factor[columnStart + inner]
                        }
                        factor[rowStart + column] = row == column ? sum.squareRoot() : sum / factor[columnStart + column]
                    }
                }
            }
        }
        self.init(dimension: dimension, packed: factor)
    }

    // Run once for each hour fitted, for the usual chance, so over plain pointers, which a debug build
    // reads far faster than a buffer's checked elements.
    /// *L*⁻¹ `vector`, by forward substitution. Traps unless `vector` holds ``dimension`` numbers.
    ///
    /// - Complexity: O(*d*²).
    func forwardSubstituted(_ vector: [Double]) -> [Double] {
        // The pointers below aren't checked, so a shorter vector would be read and written past its end
        // without a word. A wrong length is a mistake in this module, never the person's data.
        precondition(vector.count == dimension)
        var result = vector
        packed.withUnsafeBufferPointer { factor in
            result.withUnsafeMutableBufferPointer { result in
                // Neither has an address when the dimension is 0, which leaves nothing to solve.
                guard var row = factor.baseAddress, let solved = result.baseAddress else { return }
                for index in 0 ..< dimension {
                    var sum = solved[index]
                    var inner = 0
                    while inner < index {
                        sum -= row[inner] * solved[inner]
                        inner &+= 1
                    }
                    solved[index] = sum / row[index]
                    row += index + 1
                }
            }
        }
        return result
    }

    /// *A*⁻¹ `vector`: forward, then back substitution.
    ///
    /// - Complexity: O(*d*²).
    func solve(_ vector: [Double]) -> [Double] {
        var result = forwardSubstituted(vector)
        packed.withUnsafeBufferPointer { factor in
            result.withUnsafeMutableBufferPointer { result in
                for row in stride(from: dimension - 1, through: 0, by: -1) {
                    var sum = result[row]
                    for later in (row + 1) ..< dimension {
                        sum -= factor[later * (later + 1) / 2 + row] * result[later]
                    }
                    result[row] = sum / factor[row * (row + 1) / 2 + row]
                }
            }
        }
        return result
    }

    /// `vector`ᵀ *A*⁻¹ `vector`: the squared length of *L*⁻¹ `vector`.
    ///
    /// - Complexity: O(*d*²).
    func quadraticForm(_ vector: [Double]) -> Double {
        forwardSubstituted(vector).reduce(0) { $0 + $1 * $1 }
    }

    /// Whether every number is finite and every diagonal entry above 0, as a factor of a positive
    /// definite matrix is.
    var isValid: Bool {
        packed.count == dimension * (dimension + 1) / 2
            && packed.allSatisfy(\.isFinite)
            && (0 ..< dimension).allSatisfy { packed[$0 * ($0 + 1) / 2 + $0] > 0 }
    }
}
