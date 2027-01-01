// Adapted from Axiotypic.Numerics. Copyright (c) Indelvi Limited. MIT license.

import Foundation

// The noncentral t distribution averages over S = √(V / ν), with V chi-squared.
// V / 2 has a gamma distribution of shape ν / 2.
enum GammaFunction {
    private static func polynomial(_ coefficients: [Double], at x: Double) -> Double {
        coefficients.reversed().reduce(0) { $1.addingProduct(x, $0) }
    }

    // Natural logarithm of the ratio of Γ(x) to Stirling's approximation.
    static func stirlingError(_ x: Double) -> Double {
        if x < 0.5 {
            return (x + 0.5) * log((x + 1) / x) - 1 + stirlingError(x + 1)
        }
        if x < 12 {
            let t = 1 / (x + 0.5) - 0.54
            return polynomial(scaledStirlingError, at: t) / x
        }
        let square = 1 / (x * x)
        var series = 1.0 / 156
        series = 691.0 / 360360 - square * series
        series = 1.0 / 1188 - square * series
        series = 1.0 / 1680 - square * series
        series = 1.0 / 1260 - square * series
        series = 1.0 / 360 - square * series
        return (1.0 / 12 - square * series) / x
    }

    // u - log(1 + u). Near zero the leading terms cancel. Expand log(1 + u)
    // as 2 atanh(s) and combine its first term with u before rounding.
    static func deviance(_ u: Double, ratio: Double) -> Double {
        if abs(u) > 0.5 { return u - log(ratio) }
        let s = u / (2 + u)
        let square = s * s
        let terms = square > 0.05 ? 27 : square > 0.002 ? 13 : 6
        var sum = 0.0
        for i in (1...terms).reversed() {
            sum = (1.0 / Double(2 * i + 1)).addingProduct(sum, square)
        }
        return s * (u - 2 * square * sum)
    }

    // Both tails at a * ratio. Compute ratio - 1 separately to retain small
    // differences near the mean. The weight keeps tiny probabilities in range.
    static func tails(
        shape a: Double, ratio: Double, excess: Double, correction: Double, weight: Double
    ) -> (lower: Double, upper: Double) {
        let loss = deviance(excess, ratio: ratio)
        if a >= 60 && abs(excess) < 1.5 && loss <= 0.32 {
            return expandedTails(a, excess: excess, loss: loss, weight: weight)
        }

        let z = a * ratio
        let front = scaledExponential(
            -a * loss - correction, factor: weight, divisor: NormalDistribution.sqrtTwoPi * sqrt(a))
        if z <= max(a, a < 0.5 ? 0.25 : 1) {
            // Sum 1 + z / (a + 1) + z² / ((a + 1)(a + 2)) + ...
            var term = 1.0
            var sum = 1.0
            var n = 1.0
            while term > sum * 0x1p-54 {
                term *= z / (a + n)
                sum += term
                n += 1
            }
            let lower = front * sum
            return (lower, weight - lower)
        }

        let upper = front * a * fraction(a, z)
        return (weight - upper, upper)
    }

    // Continued fraction of the upper incomplete gamma function for z > a.
    private static func fraction(_ a: Double, _ z: Double) -> Double {
        var b = z - a + 1
        var c = Double.infinity
        var d = 1 / b
        var result = d
        var n = 1.0
        while true {
            let numerator = n * (a - n)
            b += 2
            d = 1 / (numerator * d + b)
            c = b + numerator / c
            let change = c * d
            result *= change
            if abs(change - 1) <= Double.ulpOfOne { return result }
            n += 1
        }
    }

    // Near the mean at large shapes, the series and fraction can take millions
    // of terms. Temme's expansion corrects a normal tail on either side.
    private static func expandedTails(
        _ a: Double, excess: Double, loss: Double, weight: Double
    ) -> (lower: Double, upper: Double) {
        let eta = copysign(sqrt(2 * loss), excess)
        var sum = 0.0
        for row in expansion.reversed() {
            sum = sum / a + polynomial(row, at: eta)
        }
        let correction = sum / (NormalDistribution.sqrtTwoPi * sqrt(a))
        let tail = NormalDistribution.scaledTail(sqrt(2 * a * loss))
        let factor = scaledExponential(-a * loss, factor: weight, divisor: 1)
        if eta > 0 {
            let upper = factor * (tail + correction)
            return (weight - upper, upper)
        }
        let lower = factor * (tail - correction)
        return (lower, weight - lower)
    }
}
