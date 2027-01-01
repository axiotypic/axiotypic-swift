// Adapted from Axiotypic.Statistics. Copyright (c) Indelvi Limited. MIT license.

import Foundation

// All arguments x here are nonnegative. Reflecting both x and the shift handles
// negative arguments without a separate integration rule.
struct NoncentralTIntegral: Sendable {
    let degrees: Double
    private(set) var shift: Double
    let correction: Double
    private let center: Double

    init(degrees: Double, shift: Double) {
        self.degrees = degrees
        self.shift = shift
        correction = GammaFunction.stirlingError(0.5 * degrees)
        // The density of log(S) at zero.
        center = sqrt(degrees / .pi) * exp(-correction)
    }

    var mirror: Self {
        var result = self
        result.shift = -shift
        return result
    }

    func density(_ x: Double) -> Double {
        let peak = Peak(self, x, power: 1)
        return peak.integral(center: center, factor: peak.scale)
    }

    func logDensity(_ x: Double) -> Double {
        let peak = Peak(self, x, power: 1)
        return peak.exponent + peak.logScale + log(center * peak.area) - NormalDistribution.logSqrtTwoPi
    }

    func normalDensityAverage(_ x: Double) -> Double {
        Peak(self, x, power: 0).integral(center: center, factor: 1)
    }

    // Scale before summing so that individual terms can be smaller than the
    // least positive Double. Only round back to probability units at the end.
    private static let probabilityWeight = 0x1p200

    func probability(_ x: Double, upper: Bool) -> Double {
        scaledProbability(x, upper: upper) / Self.probabilityWeight
    }

    private func scaledProbability(_ x: Double, upper: Bool) -> Double {
        let weight = Self.probabilityWeight
        // Integrate the smaller tail. If the first choice is large, compute the other
        // one directly so that subtraction never has to recover a small probability.
        var useUpper = x >= shift
        var tail = integrateTail(x, upper: useUpper, weight: weight)
        if tail > 0.6 * weight {
            useUpper.toggle()
            tail = integrateTail(x, upper: useUpper, weight: weight)
        }
        return upper == useUpper ? tail : weight - tail
    }

    private func integrateTail(_ x: Double, upper: Bool, weight: Double) -> Double {
        let peak = Peak(self, x, power: 1)
        // Average over the more concentrated variable. Start at the larger of the
        // peaks of its density and of the product with the other density.
        if degrees >= 4 && x * x < 2 * degrees {
            func value(_ distance: Double, _ scale: Double, _ excess: Double) -> Double {
                let growth = expm1(distance)
                let u = excess + (1 + excess) * growth * (2 + growth)
                let z = (-shift).addingProduct(x, scale).addingProduct(x * scale, growth)
                let tail = NormalDistribution.upperTail(upper ? z : -z, weight: weight)
                if u <= -1 || tail == 0 { return 0 }
                let loss = GammaFunction.deviance(u, ratio: 1 + u)
                return scaledExponential(-0.5 * degrees * loss, factor: center * tail, divisor: 1)
            }
            let moved = value(0, peak.scale, peak.excess) > value(0, 1, 0)
            return Self.sum(step: 1 / sqrt(2 * degrees)) {
                value($0, moved ? peak.scale : 1, moved ? peak.excess : 0)
            }
        }

        // Integrate over log(W) for positive W = Z + δ. A value of T above x
        // requires S below W / x. Every negative W also belongs to the lower tail.
        func value(_ distance: Double, _ product: Double) -> Double {
            let growth = expm1(distance)
            let w = product.addingProduct(product, growth)
            if w == 0 { return 0 }
            // At large shifts the spacing of adjacent values of w can be as
            // large as an integration step. Subtract before adding the change.
            let z = (product - shift).addingProduct(product, growth)
            let difference = (product - x).addingProduct(product, growth)
            let tail = scaleProbability(w, x, difference: difference, lower: upper, weight: weight)
            return NormalDistribution.standardDensity(z, weight: w * tail)
        }
        let root = sqrt(shift * shift + 4)
        let highest = shift >= 0 ? 0.5 * (shift + root) : 2 / (root - shift)
        let product = value(0, peak.product) > value(0, highest) ? peak.product : highest
        let area = Self.sum(step: 1 / sqrt(1 + product * product)) { value($0, product) }
        return upper ? area : area + NormalDistribution.upperTail(shift, weight: weight)
    }

    private func scaleProbability(
        _ w: Double, _ x: Double, difference: Double, lower: Bool, weight: Double
    ) -> Double {
        let ratio = w / x
        if ratio > 1e140 { return lower ? weight : 0 }
        if ratio < 1e-140 {
            // The square can round to zero even when its probability is large.
            let exponent = (0.5 * degrees) * (1 + 2 * (log(w) - log(x))) - correction
            let tail = scaledExponential(exponent, factor: weight, divisor: sqrt(.pi * degrees))
            return lower ? tail : weight - tail
        }
        let tails = GammaFunction.tails(
            shape: 0.5 * degrees, ratio: ratio * ratio, excess: (difference / x) * (ratio + 1),
            correction: correction, weight: weight)
        return lower ? tails.lower : tails.upper
    }

    // Integrate at equal steps in log space. At each refinement reuse the previous
    // samples and add the midpoints. Two successive changes guard against sums that
    // happen to agree before they converge. See Trefethen and Weideman (2014).
    private static func sum(step initial: Double, _ value: (Double) -> Double) -> Double {
        var step = initial
        let middle = value(0)
        var sum = middle
        func extend(_ stride: Double) -> Int {
            var last = middle
            var count = 1
            while true {
                let term = value(Double(count) * stride)
                sum += term
                if term <= last && term <= 1e-18 * sum { return count }
                last = term
                count += 1
            }
        }
        var below = extend(-step)
        var above = extend(step)
        var integral = step * sum
        var change = Double.infinity
        // At the largest shifts the rounding of individual terms can prevent agreement.
        for _ in 0..<10 {
            var middles = 0.0
            for i in -below..<above { middles += value((Double(i) + 0.5) * step) }
            let previous = integral
            integral = 0.5 * (previous + step * middles)
            let earlier = change
            change = abs(integral - previous)
            if change <= 1e-10 * integral && earlier <= 1e-5 * integral { break }
            step *= 0.5
            below *= 2
            above *= 2
        }
        return integral
    }
}

extension NoncentralTIntegral {
    // Integrate s^m φ(xs - δ) against the distribution of S. In log(s), the
    // integrand has one maximum. Divide by its height before summing so even
    // densities too small to represent have a useful logarithm.
    private struct Peak {
        let scale: Double
        let product: Double
        let excess: Double
        let logScale: Double
        let exponent: Double
        let power: Double
        let squaredRoot: Double

        init(_ distribution: NoncentralTIntegral, _ x: Double, power m: Double) {
            let degrees = distribution.degrees
            let shift = distribution.shift
            power = degrees + m
            // At the maximum, q = s √(x² + ν) solves q(q - a) = ν + m.
            let length = hypot(x, sqrt(degrees))
            let ratio = x / length
            let a = ratio * shift
            let discriminant = sqrt(a * a + 4 * power)
            let root = a >= 0 ? 0.5 * (a + discriminant) : 2 * power / (discriminant - a)
            squaredRoot = root * root
            scale = root / length
            product = ratio * root

            // The same equation gives s² - 1 and xs - δ without subtracting
            // nearly equal rounded values. The scale itself can round to zero.
            let gap = x.addingProduct(-shift, scale) / length
            excess = m / length / length - ratio * gap
            let distance = (m * ratio + degrees * gap) / root
            let near = abs(excess) < 0.5
            logScale = near ? 0.5 * log1p(excess) : log(root) - log(length)
            let loss = near ? GammaFunction.deviance(excess, ratio: 1 + excess) : excess - 2 * logScale
            exponent = -0.5 * (distance * distance + degrees * loss)
        }

        var step: Double { 1 / sqrt(power + squaredRoot) }

        func ratio(_ distance: Double) -> Double {
            let growth = expm1(distance)
            let loss = abs(growth) > 0.5 ? growth - distance : GammaFunction.deviance(growth, ratio: 1 + growth)
            return exp(-power * loss - 0.5 * squaredRoot * growth * growth)
        }

        var area: Double { NoncentralTIntegral.sum(step: step, ratio) }

        func integral(center: Double, factor: Double) -> Double {
            scaledExponential(exponent, factor: center * area / NormalDistribution.sqrtTwoPi * factor, divisor: 1)
        }
    }

    // For δ <= 0 both integrals have the same small factor. Cancel it before
    // division, even when the probability in the denominator would round to zero.
    func meanAbove(_ x: Double) -> Double {
        let peak = Peak(self, x, power: 0)
        func integrate(mean: Bool) -> Double {
            Self.sum(step: peak.step) { distance in
                let product = peak.product + peak.product * expm1(distance)
                let y = product - shift
                let tail = NormalDistribution.sqrtTwoPi * NormalDistribution.scaledTail(y)
                let value = mean ? product * tail + Self.meanDistance(y, tail) : tail
                return peak.ratio(distance) * value
            }
        }
        return integrate(mean: true) / integrate(mean: false)
    }

    // Integral of (z - y) φ(z) for z above y, divided by φ(y).
    private static func meanDistance(_ y: Double, _ tail: Double) -> Double {
        if y < 30 { return 1 - y * tail }
        // For large y the subtraction loses digits. Use 1/y² - 3/y⁴ + 15/y⁶ - ...
        let inverse = 1 / y / y
        var sum = 1.0
        for odd in stride(from: 21, through: 3, by: -2) {
            sum = 1 - Double(odd) * inverse * sum
        }
        return inverse * sum
    }

    // Solve for a positive statistic using Newton's method on log(probability)
    // against log(x). Keep bounds in case a step leaves the positive interval.
    func solve(_ probability: Double, upper: Bool, start: Double) -> Double {
        let weight = Self.probabilityWeight
        let target = probability * weight
        var low = Double.leastNormalMagnitude
        var high = Double.greatestFiniteMagnitude
        var x = max(start, 0.001)
        while true {
            let tail = scaledProbability(x, upper: upper)
            if tail == target { return x }
            if (tail < target) == upper { high = x } else { low = x }

            let peak = Peak(self, x, power: 1)
            let slope = peak.integral(center: center, factor: weight * peak.product) / tail
            let excess = (tail - target) / target
            let step = log1p(excess) / (upper ? slope : -slope)
            if max(abs(step), abs(excess)) < 1e-8 {
                let value = x * (1 + step * (1 + 0.5 * step))
                // Allow for rounding of a probability at either limit of the search.
                if value.isInfinite && (x / Double.greatestFiniteMagnitude - 1 + step) * slope <= 1e-12 {
                    return .greatestFiniteMagnitude
                }
                if value < Double.leastNormalMagnitude {
                    return (1 - x / Double.leastNormalMagnitude - step) * slope <= 1e-12 ? .leastNormalMagnitude : 0
                }
                return value
            }
            if high <= low * (1 + 1e-15) {
                if high <= Double.leastNormalMagnitude * (1 + 1e-9) { return 0 }
                if low >= Double.greatestFiniteMagnitude * (1 - 1e-9) { return .infinity }
                return x
            }
            let candidate = x * exp(step)
            x = candidate > low && candidate < high ? candidate : sqrt(low) * sqrt(high)
        }
    }
}
