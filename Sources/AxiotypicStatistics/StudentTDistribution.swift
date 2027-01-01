// Adapted from Axiotypic.Numerics and Axiotypic.Statistics. Copyright (c) Indelvi Limited. MIT license.

import Foundation

/// Student's t distribution, optionally shifted and scaled.
///
/// The degrees of freedom control how much probability lies far from the center. The scale is the
/// multiplier of a standard t value. It generally differs from the standard deviation.
public struct StudentTDistribution: Sendable {
    /// The degrees of freedom, from 0.01 to 1e15 inclusive.
    public let degreesOfFreedom: Double
    /// The center of the distribution.
    public let location: Double
    /// The positive multiplier of a standard t value.
    public let scale: Double

    private let peak: Double
    private let root: Double

    /// Creates a t distribution with a finite location and a positive, finite scale.
    ///
    /// Throws if the degrees of freedom are outside 0.01 through 1e15 or another parameter is invalid.
    public init(degreesOfFreedom: Double, location: Double = 0, scale: Double = 1) throws(DistributionError) {
        guard (0.01...1e15).contains(degreesOfFreedom) else { throw .invalidDegreesOfFreedom }
        guard location.isFinite else { throw .invalidLocation }
        guard scale.isFinite && scale > 0 else { throw .invalidScale }
        self.degreesOfFreedom = degreesOfFreedom
        self.location = location
        self.scale = scale
        root = sqrt(degreesOfFreedom)
        peak = Self.standardPeak(degreesOfFreedom)
    }

    /// Returns the height of the density curve at `x`.
    public func density(_ x: Double) -> Double {
        if x.isInfinite { return 0 }
        let (distance, factor) = distanceFromCenter(x)
        let t = distance / scale * factor
        if t > 1e9 * root {
            // Express the density in terms of the original distance. Even t itself can overflow.
            let power = farPower(t, distance: distance, factor: factor)
            let unit = distance < 1e-290 ? 0x1p32 : 1.0
            return power * (root / (distance * unit)) * (peak / factor) * (power * unit)
        }
        return scaledExponential(exponent(t), factor: peak, divisor: scale)
    }

    /// Returns the natural logarithm of the density, even when the density rounds to zero.
    public func logDensity(_ x: Double) -> Double {
        let (distance, factor) = distanceFromCenter(x)
        let t = distance / scale * factor
        let change =
            t > 1e9 * root
            ? (degreesOfFreedom + 1) * logRatio(distance, factor: factor)
            : exponent(t)
        return log(peak) - log(scale) + change
    }

    /// Returns the probability of a value at or below `x`.
    public func cumulativeProbability(_ x: Double) -> Double {
        let tail = smallerTail(x)
        return x > location ? 1 - tail : tail
    }

    /// Returns the probability of a value above `x`.
    public func upperProbability(_ x: Double) -> Double {
        let tail = smallerTail(x)
        return x > location ? tail : 1 - tail
    }

    /// Returns the value with probability `p` below it.
    ///
    /// Throws if `p` is below zero or above one.
    public func quantile(_ p: Double) throws(DistributionError) -> Double {
        try inverse(p, upper: false)
    }

    /// Returns the value with probability `p` above it.
    ///
    /// Throws if `p` is below zero or above one.
    public func upperQuantile(_ p: Double) throws(DistributionError) -> Double {
        try inverse(p, upper: true)
    }

    private func distanceFromCenter(_ x: Double) -> (distance: Double, factor: Double) {
        let distance = abs(x - location)
        return distance.isInfinite ? (abs(0.5 * x - 0.5 * location), 2) : (distance, 1)
    }

    private func exponent(_ t: Double) -> Double {
        -0.5 * (degreesOfFreedom + 1) * log1p(t * t / degreesOfFreedom)
    }

    // At this distance the 1 in 1 + t² / ν no longer affects the result. Avoid squaring t.
    private func logRatio(_ distance: Double, factor: Double) -> Double {
        0.5 * log(degreesOfFreedom) - (log(distance) - log(scale)) - log(factor)
    }

    private func farPower(_ t: Double, distance: Double, factor: Double) -> Double {
        // Split the power in two so a small scale can bring the density back into range.
        if t.isFinite { return pow(root / t, 0.5 * degreesOfFreedom) }
        return exp(0.5 * degreesOfFreedom * logRatio(distance, factor: factor))
    }

    private func smallerTail(_ x: Double) -> Double {
        if x.isNaN { return .nan }
        if x.isInfinite { return 0 }
        let (distance, factor) = distanceFromCenter(x)
        let t = distance / scale * factor
        if t > 1e9 * root {
            let power = farPower(t, distance: distance, factor: factor)
            return peak / root * power * power
        }
        return probabilities(t, weight: 1).tail
    }

    // Split the positive half of the standard distribution at t. Near the median the inverse needs
    // the area from zero to t directly. Farther out it needs the area beyond t directly.
    private func probabilities(
        _ t: Double, weight: Double, useCenter: Bool = false
    ) -> (center: Double, tail: Double, slope: Double) {
        let half = 0.5 * weight
        let slope = scaledExponential(exponent(t), factor: t * peak * weight, divisor: 1)
        if t < 1e-9 * min(1, root) { return (slope, half - slope, slope) }
        if slope == 0 { return (half, 0, 0) }

        // The tail is half the regularized incomplete beta function at ν / (ν + t²), with
        // shapes ν/2 and 1/2. Its leading factor is t times the density, which we also need for Newton's step.
        let square = t * t
        let total = degreesOfFreedom + square
        let x = degreesOfFreedom / total
        let y = square / total
        let excess = 0.5 * x * (1 - t) * (1 + t)
        let a = degreesOfFreedom / 2
        if square < min(degreesOfFreedom, 2) {
            let center = 0.5 * slope / Self.fraction(0.5, a, y, excess)
            return (center, half - center, slope)
        }
        if useCenter && degreesOfFreedom < 1 {
            let center = weight * centralArea(x, a)
            return (center, half - center, slope)
        }
        let tail = 0.5 * slope / Self.fraction(a, 0.5, x, -excess)
        return (half - tail, tail, slope)
    }

    // With few degrees of freedom the area can still be small well past √ν. Start with the
    // area up to √ν, where the beta argument is 1/2. Integrate from x to 1/2 by expanding
    // (1 - u)^(-1/2) in the beta density u^(a - 1) (1 - u)^(-1/2). Each power of u
    // contributes a factor of (1/2)^(a + k) (1 - (2x)^(a + k)) / (a + k).
    private func centralArea(_ x: Double, _ a: Double) -> Double {
        let halfPower = exp2(-a)
        let slope = root * peak * halfPower / sqrt(2.0)
        let atRoot = 0.5 * slope / Self.fraction(0.5, a, 0.5, 0.25 * (1 - degreesOfFreedom))
        var sum = -expm1(a * log(2 * x))
        var power = 1 - sum
        var coefficient = 1.0
        var k = 1.0
        while true {
            coefficient *= (k - 0.5) / (2 * k)
            power *= 2 * x
            let next = sum + coefficient * a / (a + k) * (1 - power)
            if next == sum { return atRoot + (peak / root) * halfPower * sum }
            sum = next
            k += 1
        }
    }

    // Even part of the incomplete beta continued fraction (DLMF 8.17.22). Steed's method adds
    // the change from each term. Multiplying successive ratios close to one loses those changes.
    // Compute the shortfall a(1 - x) - bx at the call site, before either share rounds to one.
    private static func fraction(_ a: Double, _ b: Double, _ x: Double, _ shortfall: Double) -> Double {
        let first = a * (shortfall + 1) / (a + 1)
        var correction = 0.0
        var change = 0.0
        var d = 0.0
        var m = 1.0
        while true {
            let odd = a + 2 * m - 1
            let numerator = (a + (m - 1)) / odd * ((a + b + (m - 1)) / odd) * m * (b - m) * x * x
            let denominator =
                m + m * (b - m) * x / odd
                + (a + m) / (odd + 2) * (shortfall + 1 + m * (2 - x))
            let previous = d
            d = 1 / (numerator * previous + denominator)
            change = numerator * d * (m == 1 ? 1 : -previous * change)
            let next = correction + change
            if next == correction { return first + correction }
            correction = next
            m += 1
        }
    }

    // Γ((ν + 1)/2) / (√(πν) Γ(ν/2)). At large ν use the difference of Stirling corrections
    // so we never subtract two large, nearly equal log gamma values.
    private static func standardPeak(_ degrees: Double) -> Double {
        let half = degrees / 2
        if half < 12 { return tgamma(half + 0.5) / (sqrt(.pi * degrees) * tgamma(half)) }
        let correction = stirlingError(half + 0.5) - stirlingError(half)
        return exp(correction + half * log1p(0.5 / half) - 0.5) / 2.5066282746310005
    }

    private static func stirlingError(_ x: Double) -> Double {
        let square = 1 / (x * x)
        var series = 1.0 / 156
        series = 691.0 / 360360 - square * series
        series = 1.0 / 1188 - square * series
        series = 1.0 / 1680 - square * series
        series = 1.0 / 1260 - square * series
        series = 1.0 / 360 - square * series
        return (1.0 / 12 - square * series) / x
    }
}

extension StudentTDistribution {
    private func inverse(_ p: Double, upper: Bool) throws(DistributionError) -> Double {
        try symmetricQuantile(p, upper: upper, center: location) { tail, sign in
            // Beyond this point the tail is (peak / √ν) (√ν / t)^ν. Invert it directly.
            let logDistance = (log(peak / root) - log(tail)) / degreesOfFreedom
            if logDistance > log(1e9) {
                // Only the scaled distance has to fit. Halve it before adding it to the location.
                let half = exp(log(scale) + logDistance + log(0.5 * root))
                return location.addingProduct(2 * sign, half)
            }
            return location.addingProduct(sign * scale, standardDistance(tail))
        }
    }

    // Apply Newton's method to log(probability) as a function of log(distance). The derivative
    // uses t times the density. A step outside the current bounds falls back to their geometric mean.
    private func standardDistance(_ p: Double) -> Double {
        let useCenter = p > 0.25
        // Compare tiny probabilities at a larger scale so subnormal rounding cannot hide the error.
        let weight = p < 1e-280 ? 0x1p200 : 1.0
        let target = (useCenter ? 0.5 - p : p) * weight
        var low = Double.leastNormalMagnitude
        var high = 1e9 * root
        var t = (0.5 - p) / peak
        while true {
            let areas = probabilities(t, weight: weight, useCenter: useCenter)
            let area = useCenter ? areas.center : areas.tail
            if area == target { return t }
            if (area < target) == useCenter {
                low = t
            } else {
                high = t
            }
            if high <= low * (1 + 4 * Double.ulpOfOne) { return t }
            let excess = (area - target) / target
            let step = log1p(excess) * (useCenter ? -area : area) / areas.slope
            let candidate = t * exp(step)
            if max(abs(step), abs(excess)) < 1e-8 { return candidate }
            t = candidate > low && candidate < high ? candidate : sqrt(low) * sqrt(high)
        }
    }
}
