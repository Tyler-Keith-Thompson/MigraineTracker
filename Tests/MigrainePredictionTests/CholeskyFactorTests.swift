import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigrainePrediction

@Suite
struct CholeskyFactorTests {
    // [[4, 2], [2, 5]] = L Lᵀ with L = [[2, 0], [1, 2]]; its inverse is [[5, -2], [-2, 4]] / 16.
    @Test func aTwoByTwoMatrixFactorsByHand() {
        let matrix: [Double] = [4, 2, 2, 5]
        let expectedPacked: [Double] = [2, 1, 2]
        let expectedSolution: [Double] = [(5 - 2 * 2) / 16.0, (-2 + 4 * 2) / 16.0]
        let expectedForm = 1 * expectedSolution[0] + 2 * expectedSolution[1]

        let sut = CholeskyFactor(decomposing: matrix, dimension: 2)

        #expect(sut.packed == expectedPacked)
        #expect(sut.solve([1, 2]) == expectedSolution)
        #expect(abs(sut.quadraticForm([1, 2]) - expectedForm) < 1e-15)
        #expect(sut.isValid)
    }

    // Only the lower triangle is read: whatever stands above the diagonal changes nothing.
    @Test func onlyTheLowerTriangleIsRead() {
        let expected = CholeskyFactor(decomposing: [9, 0, 0, 3, 5, 0, 0, 1, 2], dimension: 3)

        let actual = CholeskyFactor(decomposing: [9, 7, -4, 3, 5, 11, 0, 1, 2], dimension: 3)

        #expect(actual == expected)
    }

    @Test func aFactorWithADiagonalOfZeroOrOfTheWrongSizeIsNotValid() {
        let expected = [false, false, false, true]

        let actual = [
            CholeskyFactor(dimension: 2, packed: [1, 0, 0]).isValid,
            CholeskyFactor(dimension: 2, packed: [1, 0]).isValid,
            CholeskyFactor(dimension: 2, packed: [1, .nan, 1]).isValid,
            CholeskyFactor(dimension: 2, packed: [1, -3, 1]).isValid
        ]

        #expect(actual == expected)
    }

    // Against a naive reference: Gauss-Jordan elimination of a random positive definite matrix
    // (a random matrix times its transpose, plus the identity) solves the same systems.
    @Test("Solving through the factor matches Gauss-Jordan elimination", .tags(.randomized))
    func solvingMatchesGaussJordan() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let dimension = generator.integer(in: 1 ... 7)
            let random = (0 ..< dimension * dimension).map { _ in generator.uniform(in: -2 ..< 2) }
            var matrix = [Double](repeating: 0, count: dimension * dimension)
            for row in 0 ..< dimension {
                for column in 0 ..< dimension {
                    let sum = (0 ..< dimension).reduce(0.0) { $0 + random[row * dimension + $1] * random[column * dimension + $1] }
                    matrix[row * dimension + column] = sum + (row == column ? 1 : 0)
                }
            }
            let vector = (0 ..< dimension).map { _ in generator.uniform(in: -3 ..< 3) }
            func gaussJordan() -> [Double] {
                var augmented = (0 ..< dimension).map { row in Array(matrix[(row * dimension) ..< ((row + 1) * dimension)]) + [vector[row]] }
                for pivot in 0 ..< dimension {
                    let divisor = augmented[pivot][pivot]
                    augmented[pivot] = augmented[pivot].map { $0 / divisor }
                    for row in 0 ..< dimension where row != pivot {
                        let factor = augmented[row][pivot]
                        augmented[row] = zip(augmented[row], augmented[pivot]).map { $0 - factor * $1 }
                    }
                }
                return augmented.map { $0[dimension] }
            }
            let expected = gaussJordan()
            let expectedForm = zip(vector, expected).reduce(0.0) { $0 + $1.0 * $1.1 }

            let sut = CholeskyFactor(decomposing: matrix, dimension: dimension)
            let actual = sut.solve(vector)

            #expect(zip(actual, expected).allSatisfy { abs($0 - $1) < 1e-9 }, "seed \(seed)")
            #expect(abs(sut.quadraticForm(vector) - expectedForm) < 1e-9, "seed \(seed)")
            #expect(sut.isValid, "seed \(seed)")
        }
    }
}
