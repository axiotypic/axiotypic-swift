// Adapted from Axiotypic.Statistics. Copyright (c) Indelvi Limited. MIT license.

import Foundation

/// The distribution of a t statistic when the true difference is a given number of standard errors.
///
/// Write the statistic as (Z + δ) / S. Z is standard normal, δ is the noncentrality, and
/// S is the sample standard error divided by the true standard error. S² times the degrees
/// of freedom has a chi-squared distribution independent of Z.
public struct NoncentralStudentTDistribution: Sendable {
    /// The degrees of freedom, from 0.01 to 1e15 inclusive.
    public let degreesOfFreedom: Double
    /// The true difference from the value under test, divided by the true standard error.
    public let noncentrality: Double

    private let central: StudentTDistribution?
    private let integral: NoncentralTIntegral

    /// Creates a distribution with the given degrees of freedom and signed shift.
    ///
    /// Throws if the degrees of freedom are outside 0.01 through 1e15 or the noncentrality
    /// is outside -1e15 through 1e15. Neither parameter can be NaN.
    public init(degreesOfFreedom: Double, noncentrality: Double) throws(DistributionError) {
        guard (0.01...1e15).contains(degreesOfFreedom) else { throw .invalidDegreesOfFreedom }
        guard (-1e15...1e15).contains(noncentrality) else { throw .invalidNoncentrality }
        self.degreesOfFreedom = degreesOfFreedom
        self.noncentrality = noncentrality
        central = noncentrality == 0 ? try StudentTDistribution(degreesOfFreedom: degreesOfFreedom) : nil
        integral = NoncentralTIntegral(degrees: degreesOfFreedom, shift: noncentrality)
    }

    /// The mean of the statistic, or NaN at one degree of freedom or fewer.
    public var mean: Double {
        degreesOfFreedom > 1 ? noncentrality * meanRatio : .nan
    }

    /// The variance of the statistic.
    ///
    /// It is NaN at one degree of freedom or fewer. It is infinite when the degrees of
    /// freedom exceed one but do not exceed two.
    public var variance: Double {
        guard degreesOfFreedom > 2 else { return degreesOfFreedom > 1 ? .infinity : .nan }
        let ratio = degreesOfFreedom / (degreesOfFreedom - 2)
        return ratio + noncentrality * noncentrality * varianceOfReciprocalScale(ratio)
    }

    /// Returns the height of the density curve at `x`.
    public func density(_ x: Double) -> Double {
        if let central { return central.density(x) }
        guard x.isFinite else { return x.isNaN ? .nan : 0 }
        return (x < 0 ? integral.mirror : integral).density(abs(x))
    }

    /// Returns the natural logarithm of the density, even when the density rounds to zero.
    public func logDensity(_ x: Double) -> Double {
        if let central { return central.logDensity(x) }
        guard x.isFinite else { return x.isNaN ? .nan : -.infinity }
        return (x < 0 ? integral.mirror : integral).logDensity(abs(x))
    }

    /// Returns the probability of a statistic at or below `x`.
    public func cumulativeProbability(_ x: Double) -> Double {
        if let central { return central.cumulativeProbability(x) }
        return probability(x, upper: false)
    }

    /// Returns the probability of a statistic above `x`.
    public func upperProbability(_ x: Double) -> Double {
        if let central { return central.upperProbability(x) }
        return probability(x, upper: true)
    }

    /// Returns the value with probability `p` below it.
    ///
    /// Throws if `p` is below zero or above one.
    public func quantile(_ p: Double) throws(DistributionError) -> Double {
        if let central { return try central.quantile(p) }
        return try inverse(p, upper: false)
    }

    /// Returns the value with probability `p` above it.
    ///
    /// Throws if `p` is below zero or above one.
    public func upperQuantile(_ p: Double) throws(DistributionError) -> Double {
        if let central { return try central.upperQuantile(p) }
        return try inverse(p, upper: true)
    }

    private func probability(_ x: Double, upper: Bool) -> Double {
        if x.isNaN { return .nan }
        if x.isInfinite { return (x < 0) == upper ? 1 : 0 }
        if x == 0 { return NormalDistribution.upperTail(upper ? -noncentrality : noncentrality) }
        if let offset = nearCenter(x, inverse: false) {
            let z = offset - noncentrality
            return NormalDistribution.upperTail(upper ? z : -z)
        }
        if x < 0 { return integral.mirror.probability(-x, upper: !upper) }
        return integral.probability(x, upper: upper)
    }

    private func inverse(_ p: Double, upper: Bool) throws(DistributionError) -> Double {
        if p.isNaN { return .nan }
        guard (0...1).contains(p) else { throw .invalidProbability }
        // Reflect the statistic and shift together to solve for the smaller tail.
        let tail = min(p, 1 - p)
        let reflected = p == 0.5 ? noncentrality < 0 : upper == (p > 0.5)
        if tail == 0 { return reflected ? -.infinity : .infinity }
        let distribution = reflected ? integral.mirror : integral
        let start = try NormalDistribution.standard.upperQuantile(tail) + distribution.shift
        if start == 0 { return 0 }
        if let x = nearCenter(reflected ? -start : start, inverse: true) { return x }
        let value =
            start > 0
            ? distribution.solve(tail, upper: true, start: start)
            : -distribution.mirror.solve(tail, upper: false, start: -start)
        return reflected ? -value : value
    }

    // Near the median, different x can give the same rounded probability of 1/2.
    // Instead solve Φ(z - δ) = E[Φ(xS - δ)] directly for z or x. The cubic terms
    // use E[S] = c, E[S²] = 1 and E[S³] = c(1 + 1/ν). Bound both δ and
    // x √(1 + 1/ν) by 1e-4 so the omitted fourth-order relative terms are small.
    private func nearCenter(_ value: Double, inverse: Bool) -> Double? {
        guard abs(value) <= 1e-4, abs(noncentrality) <= 1e-4 else { return nil }
        let c = StudentTDistribution.standardPeak(degreesOfFreedom) * NormalDistribution.sqrtTwoPi
        let x = inverse ? value / c : value
        let ratio = 1 + 1 / degreesOfFreedom
        guard x * x * ratio <= 1e-8 else { return nil }
        let change = noncentrality * x * (1 - c * c) / (2 * c) - x * x * (ratio - c * c) / 6
        return inverse ? x * (1 - change) : x * c * (1 + change)
    }

    // The planner averages the estimate Z + δ. Count estimates as zero when
    // the statistic does not exceed the cutoff. Reuse the probability of
    // exceeding x from the power calculation. Planning requires ν >= 1.
    func partialMean(above x: Double, probability: Double) -> Double {
        guard degreesOfFreedom >= 1, x >= 0 else { return .nan }
        if probability == 0 { return 0 }
        if noncentrality < 0 { return probability * meanAbove(x) }
        return noncentrality * probability + integral.normalDensityAverage(x)
    }

    // Mean estimate given a significant result in the wrong direction. The probability
    // of such a result can round to zero even when its conditional mean is finite.
    func meanAbove(_ x: Double) -> Double {
        guard degreesOfFreedom >= 1, x >= 0, x.isFinite, noncentrality <= 0 else { return .nan }
        return integral.meanAbove(x)
    }

    // E[1/S] = √(ν/2) Γ((ν-1)/2) / Γ(ν/2). Near ν = 1, subtract before dividing.
    private var meanRatio: Double {
        let half = 0.5 * degreesOfFreedom
        let ratio = half < 1 ? log((half - 0.5) / half) : log1p(-0.5 / half)
        return exp((half - 1) * ratio + 0.5 + GammaFunction.stirlingError(half - 0.5) - integral.correction)
    }

    private func varianceOfReciprocalScale(_ ratio: Double) -> Double {
        if degreesOfFreedom < 60 {
            let mean = meanRatio
            return ratio - mean * mean
        }
        // For large ν the difference above loses digits. Expand it in powers of 1/ν.
        return Self.varianceCoefficients.reversed().reduce(0) { ($0 + $1) / degreesOfFreedom }
    }

    private static let varianceCoefficients: [Double] = [
        1.0 / 2, 15.0 / 8, 83.0 / 16, 1_605.0 / 128, 7_163.0 / 256,
        60_795.0 / 1_024, 250_819.0 / 2_048, 8_183_085.0 / 32_768,
        33_204_863.0 / 65_536, 267_051_345.0 / 262_144,
    ]
}
