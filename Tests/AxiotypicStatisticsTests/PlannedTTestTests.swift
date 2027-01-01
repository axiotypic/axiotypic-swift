import AxiotypicStatistics
import Foundation
import Testing

struct PlannedTTestTests {
    @Test func studyDesignerTargets() throws {
        let test = try PlannedTTest(.twoSample, standardDeviation: 10, alternative: .greater, level: 0.025)
        let gains = try NormalDistribution(mean: 5, standardDeviation: 3)
        let planned = try test.result(size: 64, effect: 5)
        #expect(planned.degreesOfFreedom == 126)
        #expect(abs(planned.standardError - 1.7677669529663689) < 1e-14)
        #expect(abs(planned.criticalEstimate - 3.4983588310909934) < 1e-9)
        #expect(abs(planned.power - 0.80145862336793) < 1e-9)
        #expect(abs(try test.probabilityOfSuccess(size: 64, effects: gains) - 0.6668610062478859) < 1e-9)
        let power = try test.findSize(target: 0.8, effect: 5)
        let success = try test.findSize(target: 0.8, effects: gains)
        #expect(power.status == .found)
        #expect(power.size == 64)
        #expect(power.probability == planned.power)
        #expect(try test.power(size: 63, effect: 5) < 0.8)
        #expect(success.status == .found)
        #expect(success.size == 148)
        #expect(abs(success.probability - 0.8001539263922) < 1e-9)
        #expect(try test.probabilityOfSuccess(size: 147, effects: gains) < 0.8)

        let high = try test.findSize(target: 0.98, effect: 5)
        #expect(high.size == 130)
        #expect(high.probability >= 0.98)
        #expect(try test.power(size: 129, effect: 5) < 0.98)
        let impossible = try test.findSize(target: 0.98, effects: gains)
        #expect(impossible.status == .outOfReach)
        #expect(impossible.size == nil)
        #expect(abs(impossible.ceiling - 0.952209647727185) < 1e-14)
        let limited = try test.findSize(target: 0.8, effects: gains, largestSize: 147)
        #expect(limited.status == .largestSizeTooSmall)
        #expect(limited.size == nil)
        #expect(abs(limited.probability - 0.799367897083919) < 1e-9)
    }

    // PlannedTTestTests in axiotypic-dotnet checks both tails to a tighter tolerance.
    @Test func twoSidedRisks() throws {
        let test = try PlannedTTest(.twoSample, standardDeviation: 10)
        #expect(abs(try test.power(size: 64, effect: 5) - 0.801459557922254) < 1e-12)
        for effect in [-2.0, 2] {
            let result = try test.result(size: 20, effect: effect)
            #expect(abs(result.power - 0.094567327617303) < 1e-12)
            #expect(abs(result.wrongSignRate - 0.052730864706878) < 1e-12)
            #expect(abs(result.exaggeration - 3.76740231852206) < 1e-11)
        }
        let null = try test.result(size: 20, effect: 0)
        #expect(abs(null.power - test.level) < 1e-13)
        #expect(null.wrongSignRate.isNaN)
        #expect(null.exaggeration.isNaN)
    }

    @Test func oneSidedDirection() throws {
        for design in [PlannedTTest.Design.oneSample, .paired] {
            let test = try PlannedTTest(design, standardDeviation: 1, alternative: .less, level: 0.01)
            let result = try test.result(size: 20, effect: -0.5)
            #expect(abs(result.power - 0.401803463870151) < 1e-12)
            #expect(result.degreesOfFreedom == 19)
            #expect(result.criticalEstimate < 0)
            #expect(result.wrongSignRate == 0)
            #expect(try test.result(size: 20, effect: 0.5).wrongSignRate == 1)
        }
        let test = try PlannedTTest(.oneSample, standardDeviation: sqrt(21.0), alternative: .greater, level: 0.025)
        let rare = try test.result(size: 21, effect: -40)
        #expect(rare.power == 0)
        #expect(rare.wrongSignRate == 1)
        #expect(abs(rare.exaggeration / 0.01230884155118814 - 1) <= 1e-13)
    }

    @Test func smallestDetectableEffect() throws {
        let two = try PlannedTTest(.twoSample, standardDeviation: 10)
        #expect(abs(try two.findEffect(size: 40, target: 0.8) - 6.342985291375) < 1e-9)
        for direction in [PlannedTTest.Alternative.greater, .less, .twoSided] {
            for (n, level, target) in [(40, 0.05, 0.8), (2, 0.05, 0.9), (2, 1e-12, 0.99), (1_000_000, 0.001, 0.0011)] {
                let test = try PlannedTTest(.twoSample, standardDeviation: 10, alternative: direction, level: level)
                let effect = try test.findEffect(size: n, target: target)
                #expect((effect < 0) == (direction == .less))
                #expect(abs(try test.power(size: n, effect: effect) - target) < 1e-10)
            }
        }
    }

    @Test func fixedEffectSearchLimits() throws {
        let two = try PlannedTTest(.twoSample, standardDeviation: 10)
        let limited = try two.findSize(target: 0.8, effect: 5, largestSize: 63)
        #expect(limited.status == .largestSizeTooSmall)
        #expect(limited.size == nil)
        #expect(limited.ceiling == 1)
        #expect(limited.probability == (try two.power(size: 63, effect: 5)))
        #expect(try two.findSize(target: 0.8, effect: -5, largestSize: 64).size == 64)
        #expect(try two.findSize(target: 0.8, effect: 500, largestSize: 2).size == 2)
        let less = try PlannedTTest(.paired, standardDeviation: 10, alternative: .less)
        for plan in [try two.findSize(target: 0.8, effect: 0), try less.findSize(target: 0.8, effect: 5)] {
            #expect(plan.status == .outOfReach)
            #expect(plan.size == nil)
            #expect(plan.ceiling == 0.05)
            #expect(plan.probability <= plan.ceiling + 1e-12)
        }
    }

    @Test func detectableEffectMeetsTheTargetAtThePlannedSize() throws {
        for direction in [PlannedTTest.Alternative.greater, .less, .twoSided] {
            let test = try PlannedTTest(.oneSample, standardDeviation: 10, alternative: direction, level: 0.025)
            let effect = try test.findEffect(size: 64, target: 0.9)
            #expect(try test.power(size: 64, effect: effect) >= 0.9)
            #expect(try test.findSize(target: 0.9, effect: effect).size == 64)
        }

        let tiny = try PlannedTTest(.paired, standardDeviation: .leastNonzeroMagnitude)
        #expect(try tiny.findEffect(size: 64, target: 0.8) == .leastNonzeroMagnitude)
        let large = try PlannedTTest(.twoSample, standardDeviation: .greatestFiniteMagnitude)
        #expect(try large.findEffect(size: 2, target: 0.8) == .infinity)
    }

    // Independent integrals from PlannedTTestTests.ProbabilityOfSuccess_MatchesTheReference_InBothDirections.
    @Test func uncertainEffectsInBothDirections() throws {
        let up = try PlannedTTest(.twoSample, standardDeviation: 10, alternative: .greater, level: 0.025)
        let down = try PlannedTTest(.twoSample, standardDeviation: 10, alternative: .less, level: 0.025)
        for (size, mean, spread, expected) in [
            (10_000, 5.0, 3.0, 0.9420421299944559),
            (1_000_000, 5, 3, 0.9512771644768581),
            (10_000, 50, 30, 0.9512771197138068),
            (20, -9, 4, 0.0009528177359733214),
        ] {
            let gains = try NormalDistribution(mean: mean, standardDeviation: spread)
            let losses = try NormalDistribution(mean: -mean, standardDeviation: spread)
            let success = try up.probabilityOfSuccess(size: size, effects: gains)
            #expect(abs(success - expected) <= 1e-11 * expected)
            #expect(try down.probabilityOfSuccess(size: size, effects: losses) == success)
        }
        let certain = try NormalDistribution(mean: 3, standardDeviation: 1e-5)
        let fixed = try up.power(size: 64, effect: 3)
        #expect(abs(try up.probabilityOfSuccess(size: 64, effects: certain) - fixed) < 1e-8)
        let losses = try NormalDistribution(mean: -100, standardDeviation: 1)
        #expect(try up.probabilityOfSuccess(size: 100, effects: losses) == 0)
        #expect(try up.findSize(target: 0.1, effects: losses).status == .outOfReach)
        #expect(try up.findSize(target: 0.5, effects: .standard).status == .outOfReach)
    }

    @Test func successWhenNearlyAllEffectsPointTheSameWay() throws {
        // Orient the estimate toward the intended direction. At size 3 it has
        // mean 12√3 and variance 4 in units of the standard error.
        // With two degrees of freedom S² is exponential with mean one. For a
        // positive estimate W the chance of significance is 1 - exp(-W² / c²).
        // Integrating this over the normal W gives the expression below. The
        // chance that either the true effect or W is negative is below 1e-24.
        let c = try StudentTDistribution(degreesOfFreedom: 2).upperQuantile(0.001)
        let denominator = c * c + 8
        let expected = 1 - c / sqrt(denominator) * exp(-432 / denominator)
        for unit in [Double.leastNonzeroMagnitude, 1, 1e307] {
            for direction in [PlannedTTest.Alternative.greater, .less, .twoSided] {
                let level = direction == .twoSided ? 0.002 : 0.001
                let test = try PlannedTTest(.oneSample, standardDeviation: unit, alternative: direction, level: level)
                let effects = try NormalDistribution(
                    mean: (direction == .less ? -12 : 12) * unit, standardDeviation: unit)
                #expect(abs(try test.probabilityOfSuccess(size: 3, effects: effects) - expected) < 1e-13)
            }
        }
    }

    @Test func tinyPositiveEffectsMeetTheLevelAtTheSmallestSize() throws {
        let test = try PlannedTTest(.twoSample, standardDeviation: 10, alternative: .greater, level: 0.025)
        // A negative effect has probability below 3e-89. The increase in power
        // exceeds that loss, but rounds away when added to the significance level.
        let gains = try NormalDistribution(mean: 1e-25, standardDeviation: 5e-27)
        #expect(try test.probabilityOfSuccess(size: 2, effects: gains) == test.level)
        #expect(try test.findSize(target: test.level, effects: gains, largestSize: 2).size == 2)
    }

    @Test func narrowTransitionInPower() throws {
        let test = try PlannedTTest(.oneSample, standardDeviation: 1, alternative: .greater)
        let effects = try NormalDistribution(mean: 1.285, standardDeviation: 1)
        let before = try test.probabilityOfSuccess(size: 233_673, effects: effects)
        #expect(abs(before - 0.89999999978965211) < 1e-13)
        let first = try test.findSize(target: 0.9, effects: effects)
        #expect(first.size == 233_674)
        #expect(first.probability >= 0.9)
    }

    @Test func unitsDoNotChangePower() throws {
        let plain = try PlannedTTest(.oneSample, standardDeviation: 1)
        let reference = try plain.result(size: 9, effect: 2)
        for unit in [Double.leastNonzeroMagnitude, 1e-310, 1e300] {
            let scaled = try PlannedTTest(.oneSample, standardDeviation: unit)
            let result = try scaled.result(size: 9, effect: 2 * unit)
            #expect(result.power == reference.power)
            #expect(result.exaggeration == reference.exaggeration)
            #expect(result.criticalEstimate == reference.criticalEstimate * unit)
            #expect(try scaled.findSize(target: 0.8, effect: unit).size == 10)
        }
    }

    @Test func unitsDoNotChangeSuccessOrRequiredSize() throws {
        // The Study Designer example in units that can round an intermediate
        // gain to zero or infinity, although all the inputs are finite.
        for unit in [Double.leastNonzeroMagnitude, 1.7e307] {
            let test = try PlannedTTest(.twoSample, standardDeviation: 10 * unit, alternative: .greater, level: 0.025)
            let gains = try NormalDistribution(mean: 5 * unit, standardDeviation: 3 * unit)
            let success = try test.probabilityOfSuccess(size: 64, effects: gains)
            #expect(abs(success - 0.6668610062478857) < 1e-12)
            #expect(try test.findSize(target: 0.8, effects: gains).size == 148)
        }
    }

    @Test func wideRangeOfEffectsApproachesTheCeiling() throws {
        let test = try PlannedTTest(.oneSample, standardDeviation: 1, alternative: .greater)
        // At this spread almost every positive effect gives a significant result.
        let effects = try NormalDistribution(mean: -1e16, standardDeviation: 1e16)
        let chance = try test.probabilityOfSuccess(size: 3, effects: effects)
        #expect(abs(chance - effects.upperProbability(0)) < 1e-14)
        let wide = try NormalDistribution(mean: 0, standardDeviation: .greatestFiniteMagnitude)
        #expect(try test.probabilityOfSuccess(size: 3, effects: wide) == 0.5)
        let noisy = try PlannedTTest(.oneSample, standardDeviation: 10, alternative: .greater)
        let narrow = try NormalDistribution(mean: 0, standardDeviation: .leastNonzeroMagnitude)
        #expect(try noisy.probabilityOfSuccess(size: 3, effects: narrow) == noisy.level / 2)
    }

    @Test func invalidPlans() throws {
        for sd in [Double.nan, .infinity, 0, -1] {
            #expect(throws: PlanningError.invalidStandardDeviation) {
                try PlannedTTest(.paired, standardDeviation: sd)
            }
        }
        for level in [Double.nan, .infinity, 0, 1e-13, 0.5, 1] {
            #expect(throws: PlanningError.invalidLevel) {
                try PlannedTTest(.twoSample, standardDeviation: 1, level: level)
            }
        }
        let test = try PlannedTTest(.oneSample, standardDeviation: 1)
        #expect(throws: PlanningError.invalidEffect) { try test.result(size: 20, effect: .nan) }
        #expect(throws: PlanningError.invalidEffect) { try test.power(size: 20, effect: .infinity) }
        #expect(throws: PlanningError.invalidEffect) { try test.findSize(target: 0.8, effect: -.infinity) }
        #expect(throws: PlanningError.invalidSize) { try test.result(size: 1, effect: 1) }
        #expect(throws: PlanningError.invalidSize) { try test.findSize(target: 0.8, effect: 1, largestSize: 1) }
        #expect(throws: PlanningError.invalidSize) { try test.probabilityOfSuccess(size: 0, effects: .standard) }
        #expect(throws: PlanningError.invalidTarget) { try test.findEffect(size: 20, target: test.level) }
        #expect(throws: PlanningError.invalidTarget) { try test.findSize(target: .nan, effect: 1) }
        for target in [0.0, 1, .nan] {
            #expect(throws: PlanningError.invalidTarget) { try test.findSize(target: target, effects: .standard) }
        }
    }

    @Test func targetJustAboveTheLevel() throws {
        let test = try PlannedTTest(.oneSample, standardDeviation: 1, alternative: .greater)
        #expect(try test.power(size: 3, effect: 0) == test.level)
        let effect = try test.findEffect(size: 3, target: test.level.nextUp)
        #expect(effect > 0)
        #expect(abs(try test.power(size: 3, effect: effect) - test.level.nextUp) < 1e-14)
    }

    @Test func successInTheSmallestNormalTails() throws {
        // With this much measurement noise the power over plausible positive
        // effects differs from the level by less than a rounding unit in the result.
        let test = try PlannedTTest(.twoSample, standardDeviation: 1e12, alternative: .greater, level: 0.025)
        for mean in [-38.3, -38.4] {
            let effects = try NormalDistribution(mean: mean, standardDeviation: 1)
            let expected = test.level * effects.upperProbability(0)
            #expect(try test.probabilityOfSuccess(size: 64, effects: effects) == expected)
        }
    }
}
