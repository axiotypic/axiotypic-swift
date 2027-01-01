// Adapted from Axiotypic.Statistics. Copyright (c) Indelvi Limited. MIT license.

import Foundation

/// An invalid study plan or a numerical calculation that did not reach its tolerance.
public enum PlanningError: Error, Equatable {
    /// The standard deviation must be positive and finite.
    case invalidStandardDeviation
    /// The significance level must be at least 1e-12 and below 0.5.
    case invalidLevel
    /// A study or its search limit must have at least two observations, pairs or people per group.
    case invalidSize
    /// The true effect must be finite.
    case invalidEffect
    /// A target must be below one and above the test level for power or above zero for success.
    case invalidTarget
    /// The numerical search or integral did not converge.
    case noConvergence
}

/// A t test planned before data collection.
///
/// Power assumes a single true effect. The probability of success averages over a normal
/// distribution of true effects and counts a significant finding only in the intended direction.
public struct PlannedTTest: Sendable {
    /// How a study measures its effect and counts its size.
    public enum Design: Sendable {
        /// Compare a group mean with a fixed value. Size counts observations.
        case oneSample
        /// Compare the mean difference within pairs with zero. Size counts pairs.
        case paired
        /// Compare two independent means with a common variance. Size counts people per group.
        case twoSample
    }

    /// The direction in which the test can reject the null hypothesis.
    public enum Alternative: Sendable {
        /// Only a positive difference counts.
        case greater
        /// Only a negative difference counts.
        case less
        /// Either sign counts for power. Only a positive difference counts for success.
        case twoSided
    }

    /// The study design.
    public let design: Design
    /// The standard deviation within a group, or of the differences for a paired test.
    public let standardDeviation: Double
    /// The test direction.
    public let alternative: Alternative
    /// The total probability of rejecting the null hypothesis when the true effect is zero.
    public let level: Double

    /// Creates a plan with a positive finite standard deviation and a level from 1e-12 up to but excluding 0.5.
    public init(
        _ design: Design, standardDeviation: Double, alternative: Alternative = .twoSided, level: Double = 0.05
    ) throws(PlanningError) {
        guard standardDeviation.isFinite, standardDeviation > 0 else { throw .invalidStandardDeviation }
        guard (1e-12..<0.5).contains(level) else { throw .invalidLevel }
        self.design = design
        self.standardDeviation = standardDeviation
        self.alternative = alternative
        self.level = level
    }

    /// Returns the probability of significance for a finite true effect at a size of at least two.
    public func power(size: Int, effect: Double) throws -> Double {
        guard effect.isFinite else { throw PlanningError.invalidEffect }
        let rule = try Rule(self, size: size)
        return try rule.power(shift: rule.shift(direction * effect))
    }

    /// Returns power, the risk of a wrong sign and average exaggeration among significant estimates.
    public func result(size: Int, effect: Double) throws -> PlannedTTestResult {
        guard effect.isFinite else { throw PlanningError.invalidEffect }
        let rule = try Rule(self, size: size)
        let shift = rule.shift(direction * effect)
        let statistic = try rule.statistic(shift)
        let (above, below) = rule.tails(statistic)
        let power = above + below
        let wrongSign: Double
        let exaggeration: Double
        if effect == 0 {
            wrongSign = .nan
            exaggeration = .nan
        } else if alternative != .twoSided && direction * effect < 0 {
            // The chance can round to zero even when the conditional mean is finite.
            wrongSign = 1
            exaggeration = statistic.meanAbove(rule.critical) / abs(shift)
        } else {
            wrongSign = (shift < 0 ? above : below) / power
            var total = above > 0 ? statistic.partialMean(above: rule.critical) : 0
            if below > 0 { total += try rule.statistic(-shift).partialMean(above: rule.critical) }
            exaggeration = total / power / abs(statistic.noncentrality)
        }
        return PlannedTTestResult(
            test: self, size: size, effect: effect, standardError: rule.standardError,
            degreesOfFreedom: rule.degrees, criticalEstimate: direction * rule.effect(rule.critical),
            power: power, wrongSignRate: wrongSign, exaggeration: exaggeration)
    }

    /// Finds the smallest effect in the test direction with the requested power.
    ///
    /// The target must exceed the level and be below one. A two-sided test returns the positive effect.
    /// The result is infinite if no finite effect in the test direction reaches the target.
    public func findEffect(size: Int, target: Double) throws -> Double {
        guard target > level, target < 1 else { throw PlanningError.invalidTarget }
        let rule = try Rule(self, size: size)
        // Search in measurement units. Converting a root from standard errors
        // can round it below the target and make the size search add a person.
        var upper = max(rule.standardError, Double.leastNonzeroMagnitude)
        while try rule.power(shift: rule.shift(upper)) < target {
            if upper == .greatestFiniteMagnitude { return direction * .infinity }
            upper = min(2 * upper, .greatestFiniteMagnitude)
        }
        let bracket = try brentBracket(from: 0, to: upper, absoluteTolerance: 0, relativeTolerance: 1e-14) {
            try rule.power(shift: rule.shift($0)) - target
        }
        return direction * bracket.upperBound
    }

    /// Finds the first size with at least the target power for a fixed effect.
    ///
    /// The target must exceed the level and be below one. The size limit is inclusive.
    public func findSize(target: Double, effect: Double, largestSize: Int = 1_000_000) throws -> PlannedSize {
        guard target > level, target < 1 else { throw PlanningError.invalidTarget }
        guard effect.isFinite else { throw PlanningError.invalidEffect }
        let reachable = alternative == .twoSided ? effect != 0 : direction * effect > 0
        return try PlannedSize(target: target, largestSize: largestSize, ceiling: reachable ? 1 : level) {
            try power(size: $0, effect: effect)
        }
    }

    /// Returns the chance of a real effect and a significant estimate in the intended direction.
    ///
    /// For a two-sided test the intended direction is positive and receives half the level.
    public func probabilityOfSuccess(size: Int, effects: NormalDistribution) throws -> Double {
        try Rule(self, size: size).success(effects: effects, ceiling: ceiling(effects))
    }

    /// Finds the first size with at least the target probability of success.
    ///
    /// The target must be above zero and below one. The probability of a real effect
    /// in the intended direction sets the ceiling, regardless of the size limit.
    public func findSize(
        target: Double, effects: NormalDistribution, largestSize: Int = 1_000_000
    ) throws -> PlannedSize {
        guard target > 0, target < 1 else { throw PlanningError.invalidTarget }
        let ceiling = ceiling(effects)
        return try PlannedSize(target: target, largestSize: largestSize, ceiling: ceiling) {
            try Rule(self, size: $0).success(effects: effects, ceiling: ceiling)
        }
    }

    private var direction: Double { alternative == .less ? -1 : 1 }

    private func ceiling(_ effects: NormalDistribution) -> Double {
        alternative == .less ? effects.cumulativeProbability(0) : effects.upperProbability(0)
    }
}

extension PlannedTTest {
    // For one size, reuse the same cutoff as the effect varies. Reflect a
    // lower-tailed test so that its intended direction is always above zero.
    private struct Rule {
        static let largestShift = 1e15
        let test: PlannedTTest
        let student: StudentTDistribution
        let degrees: Double
        let standardError: Double
        let critical: Double
        let precision: Double

        init(_ test: PlannedTTest, size: Int) throws {
            guard size >= 2 else { throw PlanningError.invalidSize }
            self.test = test
            let groups = test.design == .twoSample ? 2.0 : 1.0
            degrees = groups * Double(size - 1)
            precision = sqrt(Double(size) / groups)
            standardError = test.standardDeviation * sqrt(groups / Double(size))
            student = try StudentTDistribution(degreesOfFreedom: min(degrees, 1e15))
            critical = try student.upperQuantile(test.alternative == .twoSided ? test.level / 2 : test.level)
        }

        // Divide before multiplying to keep the power independent of the units,
        // even when the standard error itself would round to zero.
        func shift(_ effect: Double) -> Double {
            effect / test.standardDeviation * precision
        }

        func effect(_ shift: Double) -> Double {
            shift / precision * test.standardDeviation
        }

        func statistic(_ shift: Double) throws -> NoncentralStudentTDistribution {
            try NoncentralStudentTDistribution(
                degreesOfFreedom: min(degrees, 1e15),
                noncentrality: max(-Self.largestShift, min(shift, Self.largestShift)))
        }

        func tails(_ statistic: NoncentralStudentTDistribution) -> (Double, Double) {
            // Near zero, rounding the cutoff and then its probability can put
            // both ends of the search above target. Expand E[Φ(δ - cS)] at
            // δ = 0, where the tail is known. The first two derivatives are
            // E[φ(cS)] and c times the central t density at the cutoff c.
            let shift = statistic.noncentrality
            if abs(shift) <= 1e-7 {
                let slope = exp(-0.5 * degrees * log1p(critical * critical / degrees)) / NormalDistribution.sqrtTwoPi
                let change = shift * slope
                let curvature = shift * shift * critical * student.density(critical)
                if test.alternative != .twoSided { return (test.level + (change + curvature / 2), 0) }
                let power = test.level + curvature
                let above = power / 2 + change
                return (above, power - above)
            }
            let above = statistic.upperProbability(critical)
            let below = test.alternative == .twoSided ? statistic.cumulativeProbability(-critical) : 0
            return (above, below)
        }

        func power(shift: Double) throws -> Double {
            let (above, below) = try tails(statistic(shift))
            return above + below
        }

        func success(effects: NormalDistribution, ceiling: Double) throws -> Double {
            if ceiling == 0 { return 0 }
            // Integrate in standard deviations of the true effect. Sampling a
            // fraction of the tail probability can round it to zero. Beyond
            // 12 standard deviations from the peak of the retained tail the
            // omitted mass is less than 4e-33 of that tail.
            let mean = test.direction * effects.mean
            let zero = -mean / effects.standardDeviation
            let lower = max(-12, zero)
            let upper = max(0, zero) + 12

            // Express the shift in standard errors before sampling any effects.
            // When the range includes zero effect, measure distances from there
            // to keep the breakpoints distinct even for a very wide distribution.
            let origin = lower == zero ? zero : 0
            let initialShift = lower == zero ? 0 : shift(mean)
            let scale = shift(effects.standardDeviation)
            // At these limits either every effect on this side is detectable
            // or the power is constant over the whole interval.
            if !initialShift.isFinite || !scale.isFinite { return ceiling }
            if scale == 0 { return try ceiling * tails(statistic(initialShift)).0 }

            // In a large study the rise in power can be very narrow. Place
            // boundaries around the critical estimate so the rule samples it.
            let spread = sqrt(1 + 0.5 * critical * critical / degrees)
            let points = [-8.0, -4, -2, 0, 2, 4, 8].map { distance in
                (critical + distance * spread - initialShift) / scale
            }
            let weight = 0x1p200
            let integral = try GaussKronrod.integrate(from: lower - origin, to: upper - origin, breakpoints: points) {
                t in
                let power = try statistic(initialShift.addingProduct(t, scale)).upperProbability(critical)
                return power * NormalDistribution.standardDensity(origin + t, weight: weight)
            }
            return min(ceiling, integral.value / weight)
        }
    }
}
