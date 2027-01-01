import Foundation

/// An invalid distribution parameter or quantile probability.
public enum DistributionError: Error, Equatable {
    /// The mean must be finite.
    case invalidMean
    /// The standard deviation must be positive and finite.
    case invalidStandardDeviation
    /// The degrees of freedom must be between 0.01 and 1e15, inclusive.
    case invalidDegreesOfFreedom
    /// The noncentrality must be between -1e15 and 1e15, inclusive.
    case invalidNoncentrality
    /// The location must be finite.
    case invalidLocation
    /// The scale must be positive and finite.
    case invalidScale
    /// The probability is outside the interval from zero to one.
    case invalidProbability
}

// Both distributions are symmetric. Only reflect probabilities above one half, where 1 - p is exact.
func symmetricQuantile(
    _ p: Double, upper: Bool, center: Double, value: (Double, Double) -> Double
) throws(DistributionError) -> Double {
    if p.isNaN { return .nan }
    guard (0...1).contains(p) else { throw .invalidProbability }
    if p == 0.5 { return center }
    let tail = min(p, 1 - p)
    let sign = upper == (p < 0.5) ? 1.0 : -1.0
    return tail == 0 ? sign * .infinity : value(tail, sign)
}

// A small scale can bring a density back into range even if the exponential alone would round to zero.
func scaledExponential(_ exponent: Double, factor: Double, divisor: Double) -> Double {
    // Keep each exponential above exp(-700) when possible. Repeatedly multiplying
    // a rounded fourth root loses precision when the full exponential would fit.
    if exponent > -700 { return exp(exponent) * factor / divisor }
    if exponent > -1400 {
        let root = exp(exponent / 2)
        return root * factor / divisor * root
    }
    let root = exp(exponent / 4)
    return root * factor / divisor * root * root * root
}
