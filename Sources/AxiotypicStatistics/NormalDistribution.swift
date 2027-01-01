// Adapted from Axiotypic.Numerics. Copyright (c) Indelvi Limited. MIT license.

import Foundation

/// A normal distribution with a finite mean and a positive, finite standard deviation.
///
/// Use the upper tail directly for small probabilities. Subtracting the lower tail from one can lose all its digits.
public struct NormalDistribution: Sendable {
    /// The center of the distribution.
    public let mean: Double
    /// The spread of the distribution, in the same units as the mean.
    public let standardDeviation: Double

    /// The normal distribution with mean zero and standard deviation one.
    public static let standard = NormalDistribution()

    // Rounded from the exact constants, including the logarithm.
    static let sqrtTwoPi = 2.5066282746310005
    static let logSqrtTwoPi = 0.91893853320467274

    private init() {
        mean = 0
        standardDeviation = 1
    }

    /// Creates a distribution or throws if the mean or standard deviation is invalid.
    public init(mean: Double, standardDeviation: Double) throws(DistributionError) {
        guard mean.isFinite else { throw .invalidMean }
        guard standardDeviation.isFinite && standardDeviation > 0 else { throw .invalidStandardDeviation }
        self.mean = mean
        self.standardDeviation = standardDeviation
    }

    /// Returns the height of the density curve at `x`.
    public func density(_ x: Double) -> Double {
        Self.standardDensity(standardized(x), weight: 1, divisor: standardDeviation)
    }

    // Apply the weight before rounding a very small density to zero.
    static func standardDensity(_ z: Double, weight: Double, divisor: Double = 1) -> Double {
        if abs(z) > 60 { return 0 }
        let (exponent, correction) = halfSquare(z)
        return scaledExponential(exponent, factor: weight * correction / Self.sqrtTwoPi, divisor: divisor)
    }

    /// Returns the natural logarithm of the density, even when the density rounds to zero.
    public func logDensity(_ x: Double) -> Double {
        let z = standardized(x)
        let halfSquare = abs(z) > 1e154 ? largeHalfSquare(x) : 0.5 * z * z
        return -halfSquare - log(standardDeviation) - Self.logSqrtTwoPi
    }

    /// Returns the probability of a value at or below `x`.
    public func cumulativeProbability(_ x: Double) -> Double {
        Self.upperTail(-standardized(x))
    }

    /// Returns the probability of a value above `x`.
    public func upperProbability(_ x: Double) -> Double {
        Self.upperTail(standardized(x))
    }

    /// Returns the value with probability `p` below it.
    ///
    /// Throws if `p` is below zero or above one.
    public func quantile(_ p: Double) throws(DistributionError) -> Double {
        try symmetricQuantile(p, upper: false, center: mean, value: inverse)
    }

    /// Returns the value with probability `p` above it.
    ///
    /// Throws if `p` is below zero or above one.
    public func upperQuantile(_ p: Double) throws(DistributionError) -> Double {
        try symmetricQuantile(p, upper: true, center: mean, value: inverse)
    }

    private func inverse(_ p: Double, sign: Double) -> Double {
        // The product alone can overflow even when the result is finite.
        mean.addingProduct(sign * standardDeviation, Self.distance(p))
    }

    private func standardized(_ x: Double) -> Double {
        let difference = x - mean
        if difference.isInfinite { return (0.5 * x - 0.5 * mean) / standardDeviation * 2 }
        return difference / standardDeviation
    }

    // Near the overflow boundary, rounding the difference or the quotient can put the square on
    // the wrong side. Keep the remainder of both operations and scale down until the final product.
    private func largeHalfSquare(_ x: Double) -> Double {
        let unit = (x - mean).isInfinite ? 0.5 : 1.0
        let value = x * unit
        let center = mean * unit
        let scale = standardDeviation * unit
        let difference = value - center
        let z = difference / scale
        guard abs(z) < 2e154 else { return .infinity }
        let remainder = abs(value) >= abs(center) ? (value - difference) - center : (-center - difference) + value
        let rest = (difference.addingProduct(-z, scale) + remainder) / scale
        let product = (z / 2) * (z / 16)
        let error = (-product).addingProduct(z / 2, z / 16) + (z / 16) * rest
        return 16 * (product + error)
    }

    // Recover the rounding error in z² before taking the exponential. It matters far into the tails.
    private static func halfSquare(_ z: Double) -> (exponent: Double, correction: Double) {
        let square = z * z
        let remainder = (-square).addingProduct(z, z)
        return (-0.5 * square, 1 - 0.5 * remainder)
    }

    // exp(y² / 2) times the standard upper probability for y >= 0.
    static func scaledTail(_ y: Double) -> Double {
        series(scaledUpperNormal, at: (y - 5) / (y + 5)) / (y + 5)
    }

    static func upperTail(_ z: Double, weight: Double = 1) -> Double {
        let y = abs(z)
        // Near the mean, y + 5 and y - 5 can both lose y. Compute the signed area
        // from the mean first. For |z| < 1 it is less than 0.35.
        if y < 1 { return weight * (0.5 - 0.5 * erf(z / sqrt(2.0))) }
        if y > 44 { return z < 0 ? weight : 0 }
        let (exponent, correction) = halfSquare(y)
        let tail = scaledExponential(exponent, factor: correction * scaledTail(y) * weight, divisor: 1)
        return z < 0 ? weight - tail : tail
    }

    // The inverse for the smaller tail. Each series takes an argument between -1 and 1.
    private static func distance(_ p: Double) -> Double {
        let offset = 0.5 - p
        if offset <= 0.375 {
            let middle = 0.5 * 0.375 * 0.375
            return offset * series(centralNormalQuantile, at: (offset * offset - middle) / middle)
        }
        let r = sqrt(-log(p))
        func mapped(_ low: Double, _ high: Double) -> Double {
            ((r - low) - (high - r)) / (high - low)
        }
        if r <= 4 { return series(nearNormalQuantile, at: mapped(1.4420268866008828, 4)) }
        if r <= 10 { return series(middleNormalQuantile, at: mapped(4, 10)) }
        return series(farNormalQuantile, at: mapped(10, 27.5))
    }

    // Clenshaw's recurrence for a Chebyshev series.
    private static func series(_ coefficients: [Double], at x: Double) -> Double {
        var next = 0.0
        var afterNext = 0.0
        for coefficient in coefficients.dropFirst().reversed() {
            (next, afterNext) = ((coefficient - afterNext).addingProduct(2 * x, next), next)
        }
        return (coefficients[0] - afterNext).addingProduct(x, next)
    }
}
