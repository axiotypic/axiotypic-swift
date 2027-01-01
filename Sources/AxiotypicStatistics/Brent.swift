// Adapted from Axiotypic.Numerics. Copyright (c) Indelvi Limited. MIT license.

import Foundation

// Keep the root between two samples of opposite signs. The sample b always has
// the smaller residual. Interpolate when that shortens the search, otherwise bisect.
func brentBracket(
    from lower: Double, to upper: Double,
    absoluteTolerance: Double = 1e-12, relativeTolerance: Double = 1e-12,
    _ function: (Double) throws -> Double
) throws -> ClosedRange<Double> {
    var a = RootSample(x: lower, y: try function(lower))
    if a.y == 0 { return a.x...a.x }
    var b = RootSample(x: upper, y: try function(upper))
    if b.y == 0 { return b.x...b.x }
    guard a.y.isFinite, b.y.isFinite, a.y.sign != b.y.sign else { throw PlanningError.noConvergence }
    if abs(a.y) < abs(b.y) { swap(&a, &b) }

    var previous = a
    var previousDistance = abs(a.x - b.x)
    var bisected = true
    for _ in 0..<200 {
        let low = min(a.x, b.x)
        let high = max(a.x, b.x)
        let width = high - low
        let tolerance = absoluteTolerance + relativeTolerance * abs(b.x)
        if width <= tolerance || low.nextUp == high { return low...high }

        let distance = abs(b.x - previous.x)
        let limit = bisected ? distance : previousDistance
        var x = (low + high) / 2
        if !x.isFinite { x = low / 2 + high / 2 }
        bisected = true
        if limit > tolerance {
            var step = b.step(from: a, previous: previous)
            if abs(step) < min(0.75 * width, limit / 2) {
                if abs(step) < tolerance / 2 { step = copysign(tolerance / 2, a.x - b.x) }
                let trial = b.x + step
                if trial > low && trial < high {
                    x = trial
                    bisected = false
                }
            }
        }
        let sample = RootSample(x: x, y: try function(x))
        guard sample.y.isFinite else { throw PlanningError.noConvergence }
        if sample.y == 0 { return x...x }
        previousDistance = distance
        previous = b
        if sample.y.sign == a.y.sign { a = sample } else { b = sample }
        if abs(a.y) < abs(b.y) { swap(&a, &b) }
    }
    throw PlanningError.noConvergence
}

private struct RootSample {
    let x: Double
    let y: Double

    // Interpolate x as a function of y at zero. Two distinct values give a
    // secant, three give a quadratic. A ratio avoids multiplying two residuals.
    func step(from a: Self, previous c: Self) -> Double {
        let ratio = y / a.y
        let secant = (x - a.x) * (ratio / (1 - ratio))
        if c.y == a.y || c.y == y { return secant }
        return secant * (c.y / (c.y - a.y))
            + (c.x - x) * (y / (y - c.y)) * (a.y / (a.y - c.y))
    }
}
