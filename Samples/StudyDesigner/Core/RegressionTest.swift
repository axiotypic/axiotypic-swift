// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicStatistics
import Foundation

// The sample plans positive improvements. Reverse the sign of a decrease before calling the test.
struct RegressionTest: Sendable {
    let spread: Double
    let adjusted: Int
    var level = 0.025
    var twoSided = false

    var smallestSize: Int { adjusted + 4 }

    func statistic(size: Int) throws -> CoefficientStatistic {
        guard size >= smallestSize else { throw PlanningError.invalidSize }
        return try CoefficientStatistic(degrees: Double(size - adjusted - 2), level: twoSided ? level / 2 : level)
    }

    func power(size: Int, effect: Double) throws -> Double {
        let rule = try statistic(size: size)
        return power(rule, effect: effect)
    }

    private func power(_ rule: CoefficientStatistic, effect: Double) -> Double {
        let shift = effect / spread
        return rule.tail(shift) + (twoSided ? rule.tail(-shift) : 0)
    }

    func result(size: Int, effect: Double) throws -> StudyResult {
        let rule = try statistic(size: size)
        let shift = effect / spread
        let below = twoSided ? rule.tail(-shift) : 0
        let power = rule.tail(shift) + below
        let total = rule.meanAbove(shift) + (twoSided ? rule.meanAbove(-shift) : 0)
        // Only the displayed standard error uses the mean squared error across studies.
        let error = spread / sqrt(rule.degrees - 1)
        return StudyResult(
            size: size, standardError: error, degreesOfFreedom: rule.degrees,
            criticalEstimate: error * rule.limit, power: power, wrongSignRate: below / power,
            exaggeration: total / power / shift)
    }

    func findEffect(size: Int, target: Double) throws -> Double {
        guard level < target, target < 1 else { throw PlanningError.invalidTarget }
        let rule = try statistic(size: size)
        var low = 0.0
        var high = spread / sqrt(rule.degrees - 1)
        while power(rule, effect: high) < target { high *= 2 }
        while high - low > high * 1e-14 {
            let middle = (low + high) / 2
            if power(rule, effect: middle) >= target { high = middle } else { low = middle }
        }
        return high
    }

    func probabilityOfSuccess(size: Int, effects: NormalDistribution) throws -> Double {
        let rule = try statistic(size: size)
        // Integrate in standard deviations of the plausible gains. Only positive gains count.
        // Split near the significance threshold so a very steep rise is still sampled.
        let sd = effects.standardDeviation
        let first = max(-10, -effects.mean / sd)
        guard first < 10 else { return 0 }
        let error = spread / sqrt(rule.degrees - 1)
        let center = (rule.limit * error - effects.mean) / sd
        let width = error / sd
        var breaks = [first, 10.0]
        for z in [center - 10 * width, center] where z > first && z < 10 {
            breaks.append(z)
        }
        // In a small study, power can approach one slowly. A single interval from
        // the end of the rise to the far tail can miss that change for a wide range of gains.
        var distance = 10 * width
        while center + distance < 10 {
            if center + distance > first { breaks.append(center + distance) }
            if rule.degrees >= 30 { break }
            distance *= 8
        }
        breaks.sort()
        var sum = 0.0
        let normal = try NormalDistribution(mean: 0, standardDeviation: 1)
        for (a, b) in zip(breaks, breaks.dropFirst()) {
            try Task.checkCancellation()
            let half = (b - a) / 2
            for (x, weight) in legendre {
                let z = a + half * (1 + x)
                let gain = effects.mean + sd * z
                sum += half * weight * normal.density(z) * rule.tail(gain / spread)
            }
        }
        return min(effects.upperProbability(0), sum)
    }

    func findSize(target: Double, effect: Double, largestSize: Int = 1_000_000) throws -> StudySize {
        try search(target: target, largestSize: largestSize, ceiling: effect == 0 ? level : 1) {
            try power(size: $0, effect: effect)
        }
    }

    func findSize(target: Double, effects: NormalDistribution, largestSize: Int = 1_000_000) throws -> StudySize {
        try search(target: target, largestSize: largestSize, ceiling: effects.upperProbability(0)) {
            try probabilityOfSuccess(size: $0, effects: effects)
        }
    }

    private func search(
        target: Double, largestSize: Int, ceiling: Double, evaluate: (Int) throws -> Double
    ) throws -> StudySize {
        guard largestSize >= smallestSize else { throw PlanningError.invalidSize }
        var low = smallestSize - 1
        var high = target < ceiling ? smallestSize : largestSize
        var chance = try evaluate(high)
        while chance < target && high < largestSize {
            try Task.checkCancellation()
            low = high
            high += min(high, largestSize - high)
            chance = try evaluate(high)
        }
        let found = target < ceiling && chance >= target
        while found && high - low > 1 {
            try Task.checkCancellation()
            let middle = (low + high) / 2
            let value = try evaluate(middle)
            if value >= target {
                high = middle
                chance = value
            } else {
                low = middle
            }
        }
        return StudySize(
            size: found ? high : nil, largestSize: largestSize, probability: chance, ceiling: ceiling,
            status: found ? .found : target < ceiling ? .largestSizeTooSmall : .outOfReach)
    }
}

struct StudyResult: Sendable {
    let size: Int
    let standardError, degreesOfFreedom, criticalEstimate, power, wrongSignRate, exaggeration: Double
}

struct StudySize: Sendable {
    let size: Int?
    let largestSize: Int
    let probability, ceiling: Double
    let status: PlannedSize.Status
}

// Under the normal model, two independent sums of squares determine the variation
// of the cause and the residual noise. Their square roots form a right triangle.
// Conditional on its angle the statistic is a shifted, scaled central t variable.
// Average over the angle, which is independent of the length of the hypotenuse.
struct CoefficientStatistic: Sendable {
    let degrees: Double
    let limit: Double
    private let student: StudentTDistribution
    private typealias Angle = (weight: Double, stretch: Double, move: Double)
    private let angles: [Angle]
    private let first, last, peak, mass: Double

    init(degrees: Double, level: Double) throws {
        self.degrees = degrees
        limit = try StudentTDistribution(degreesOfFreedom: degrees).upperQuantile(level)
        let combined = 2 * degrees + 1
        student = try StudentTDistribution(degreesOfFreedom: combined)
        let mode = atan(sqrt((degrees - 1) / degrees))
        let reach = 3.5 / sqrt(degrees + 1)
        first = max(0, mode - reach)
        last = min(Double.pi / 2, mode + reach)
        peak = Self.logDensity(mode, degrees)
        var points: [Angle] = []
        Self.sample(first, last, degrees: degrees, peak: peak) { points.append($0) }
        mass = points.reduce(0) { $0 + $1.weight }
        angles = points
    }

    private static func logDensity(_ angle: Double, _ degrees: Double) -> Double {
        degrees * log(cos(angle)) + (degrees - 1) * log(sin(angle))
    }

    private static func sample(
        _ lower: Double, _ upper: Double, degrees: Double, peak: Double, visit: (Angle) -> Void
    ) {
        let half = (upper - lower) / 2
        let combined = 2 * degrees + 1
        for (x, weight) in legendre {
            let angle = lower + half * (1 + x)
            let density = exp(logDensity(angle, degrees) - peak)
            visit((half * weight * density, sin(angle) * sqrt(combined / degrees), cos(angle) * sqrt(combined)))
        }
    }

    // For a large cutoff or effect, the t tail can go from almost zero to almost one
    // between two nodes. Start at the angle where its argument crosses zero and
    // integrate outwards, in steps that grow with distance from the crossing.
    private func average(at t: Double, shift: Double, _ value: (Angle, Double) -> Double) -> Double {
        var sum = 0.0
        func add(_ point: Angle) {
            sum += point.weight * value(point, point.stretch * t - point.move * shift)
        }
        let scaled = t / sqrt(degrees)
        let slope = sqrt(student.degreesOfFreedom) * hypot(scaled, shift)
        let crossing = atan2(abs(shift), abs(scaled))
        let center = min(last, max(first, crossing))
        let span = last - first
        if slope * span <= 20 || abs(center - crossing) >= span {
            for point in angles { add(point) }
        } else {
            for end in [first, last] where end != center {
                var from = center
                var step = max(8 / slope, abs(center - crossing))
                while from != end {
                    let to = end > from ? min(end, center + step) : max(end, center - step)
                    Self.sample(min(from, to), max(from, to), degrees: degrees, peak: peak, visit: add)
                    from = to
                    step *= 4
                }
            }
        }
        return sum / mass
    }

    func tail(_ shift: Double) -> Double {
        min(1, average(at: limit, shift: shift) { _, u in student.upperProbability(u) })
    }

    func density(_ t: Double, shift: Double) -> Double {
        average(at: t, shift: shift) { point, u in point.stretch * student.density(u) }
    }

    // The integral of x times the t density from u to infinity is
    // (v + u²) times the density at u divided by (v - 1), for v degrees of freedom.
    func meanAbove(_ shift: Double) -> Double {
        let v = student.degreesOfFreedom
        return average(at: limit, shift: shift) { point, u in
            let moment = (v + u * u) / (v - 1) * student.density(u)
            return shift * student.upperProbability(u) + moment / point.move
        }
    }
}

// Nodes and weights of the 48-point Gauss-Legendre rule on [-1, 1].
// Find each positive root of P48 using the three-term recurrence and Newton's method.
private let legendre: [(Double, Double)] = {
    let n = 48
    var points: [(Double, Double)] = []
    for i in 0..<(n / 2) {
        var x = cos(.pi * (Double(i) + 0.75) / (Double(n) + 0.5))
        for iteration in 0..<12 {
            var previous = 0.0
            var value = 1.0
            for k in 1...n {
                let next = (Double(2 * k - 1) * x * value - Double(k - 1) * previous) / Double(k)
                previous = value
                value = next
            }
            let slope = Double(n) * (previous - x * value) / (1 - x * x)
            let step = value / slope
            if abs(step) < 2e-16 || iteration == 11 {
                let weight = 2 / ((1 - x * x) * slope * slope)
                points.append((-x, weight))
                points.append((x, weight))
                break
            }
            x -= step
        }
    }
    return points
}()
