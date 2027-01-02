// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicStatistics
import Foundation

struct Point: Equatable, Sendable {
    let x: Double
    let y: Double
}

struct EstimateCurve: Sendable {
    let density: [Point]
    let gains: [Point]
    let losses: [Point]
    let gainChance: Double
    let lossChance: Double

    init(_ result: StudyResult, gain: Double, test: StudyTest, twoSided: Bool) throws {
        let scale = result.standardError
        let cutoff = result.criticalEstimate
        let height: (Double) -> Double
        switch test {
        case .means:
            let distribution = try NoncentralStudentTDistribution(
                degreesOfFreedom: result.degreesOfFreedom, noncentrality: gain / scale)
            gainChance = distribution.upperProbability(cutoff / scale)
            lossChance = twoSided ? distribution.cumulativeProbability(-cutoff / scale) : 0
            height = distribution.density
        case .regression(let regression):
            let rule = try regression.statistic(size: result.size)
            let shift = gain / regression.spread
            gainChance = rule.tail(shift)
            lossChance = twoSided ? rule.tail(-shift) : 0
            height = { rule.density($0, shift: shift) }
        }

        // The mode lies between zero and the shift. Sample each curve on its own
        // scale so even a narrow peak far from zero has enough points.
        var left = 0.0
        var right = gain / scale
        for _ in 0..<40 where left < right {
            let third = (right - left) / 3
            // If both densities underflow to zero, keep the side near the true gain.
            if height(left + third) <= height(right - third) {
                left += third
            } else {
                right -= third
            }
        }
        let peak = (left + right) / 2
        let threshold = 0.001 * height(peak)
        func end(_ side: Double) -> Double {
            var distance = 1.0
            while height(peak + side * distance) > threshold { distance *= 2 }
            var near = 0.0
            for _ in 0..<22 {
                let middle = (near + distance) / 2
                if height(peak + side * middle) > threshold {
                    near = middle
                } else {
                    distance = middle
                }
            }
            return (peak + side * distance) * scale
        }
        let first = end(-1)
        let last = end(1)
        let limits = twoSided ? [-cutoff, cutoff] : [cutoff]
        let grid = samples(first, last, intervals: 360, including: limits)
        density = try grid.map { x in
            try Task.checkCancellation()
            return Point(x: x, y: height(x / scale) / scale)
        }
        // Separate area series end exactly at the threshold. Never connect across the middle.
        gains = density.filter { $0.x >= cutoff }
        losses = twoSided ? density.filter { $0.x <= -cutoff } : []
    }
}

struct Sensitivity: Sendable {
    let gain: Double
    let lower: Double
    let planned: Double
    let higher: Double
}

final class StudyCurves: Sendable {
    let baseline: EstimateCurve
    let expected: EstimateCurve
    let plausible: [Point]
    let found: [Point]
    let belowZero: Double
    let sensitivity: [Sensitivity]
    let powerWithLargerSpread: Double

    init(_ a: Assumptions, result: StudyResult, gains: NormalDistribution?) throws {
        let size = result.size
        let test = try a.test()
        baseline = try EstimateCurve(result, gain: 0, test: test, twoSided: a.twoSided)
        expected = try EstimateCurve(result, gain: a.gain, test: test, twoSided: a.twoSided)
        if let gains {
            let reach = 3.4 * gains.standardDeviation
            let gainTest = try a.test(gainsOnly: true)
            // In large studies power can rise from near zero to near one between
            // adjacent samples of the gain distribution. Resolve that rise separately.
            let cutoff = result.criticalEstimate
            let step = result.standardError
            let transition = samples(max(0, cutoff - 6 * step), cutoff + 6 * step, intervals: 48)
            let grid = samples(
                a.gain - reach, a.gain + reach, intervals: 160, including: [0, a.gain, cutoff] + transition)
            plausible = grid.map { Point(x: $0, y: gains.density($0)) }
            // Success requires a real gain, even if the test also allows a loss.
            found = try plausible.filter { $0.x >= 0 }.map { point in
                try Task.checkCancellation()
                let chance = try gainTest.power(size: size, effect: point.x)
                return Point(x: point.x, y: point.y * chance)
            }
            belowZero = gains.cumulativeProbability(0)
        } else {
            plausible = []
            found = []
            belowZero = 0
        }

        let narrower = try a.test(spreadFactor: 0.8)
        let wider = try a.test(spreadFactor: 1.2)
        powerWithLargerSpread = try wider.power(size: size, effect: a.gain)
        let transition = try wider.findEffect(size: size, target: 0.95)
        let upper = axisEnd(max(a.gain * 1.4, transition * 1.5))
        let grid = samples(0, upper, intervals: 60, including: samples(0, transition, intervals: 30) + [a.gain])
        sensitivity = try grid.map { gain in
            try Task.checkCancellation()
            return try Sensitivity(
                gain: gain, lower: narrower.power(size: size, effect: gain),
                planned: test.power(size: size, effect: gain), higher: wider.power(size: size, effect: gain))
        }
    }
}

private func samples(_ first: Double, _ last: Double, intervals: Int, including extra: [Double] = []) -> [Double] {
    let grid = (0...intervals).map { i in
        i == intervals ? last : first + (last - first) * Double(i) / Double(intervals)
    }
    return Set(grid + extra.filter { $0 >= first && $0 <= last }).sorted()
}
