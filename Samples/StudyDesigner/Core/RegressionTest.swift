// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicStatistics

// A one-sided test in the direction of the regression coefficient.
struct RegressionTest {
    let spread: Double
    let adjusted: Int
    let effect: Double

    var smallestSize: Int { adjusted + 4 }

    func power(size: Int) throws -> Double {
        guard size >= smallestSize else { throw PlanningError.invalidSize }
        // A one-sample test with m = n - k - 1 has n - k - 2 degrees of freedom.
        // Scaling its deviation gives a standard error of spread / sqrt(n - k - 3).
        let m = size - adjusted - 1
        let deviation = spread * (Double(m) / Double(m - 2)).squareRoot()
        let test = try PlannedTTest(
            .oneSample, standardDeviation: deviation, alternative: effect < 0 ? .less : .greater,
            level: CausalInputs.level)
        return try test.power(size: m, effect: effect)
    }

    // First bracket the target, then find the first whole size that reaches it.
    func size(for target: Double) throws -> Int? {
        var low = smallestSize - 1
        var high = smallestSize
        while try power(size: high) < target {
            try Task.checkCancellation()
            guard high < CausalInputs.mostPeople else { return nil }
            low = high
            high = min(high * 2, CausalInputs.mostPeople)
        }
        while high - low > 1 {
            try Task.checkCancellation()
            let middle = (low + high) / 2
            if try power(size: middle) >= target {
                high = middle
            } else {
                low = middle
            }
        }
        return high
    }
}
