@testable import AxiotypicStatistics
import Foundation
import Testing

struct NoncentralStudentTDistributionTests {
    // PlannedTTestTests.Result_GivesTheRisksOfAStudyOfASmallEffect in axiotypic-dotnet.
    @Test func twoGroupsOfTwenty() throws {
        let critical = try StudentTDistribution(degreesOfFreedom: 38).upperQuantile(0.025)
        let shift = 2 / (10 * sqrt(2.0 / 20))
        let right = try NoncentralStudentTDistribution(degreesOfFreedom: 38, noncentrality: shift)
        let left = try NoncentralStudentTDistribution(degreesOfFreedom: 38, noncentrality: -shift)
        let wrong = right.cumulativeProbability(-critical)
        let correct = right.upperProbability(critical)
        let power = correct + wrong
        let total =
            right.partialMean(above: critical, probability: correct)
            + left.partialMean(above: critical, probability: wrong)
        #expect(abs(power - 0.094567327617303) < 1e-12)
        #expect(abs(wrong / power - 0.052730864706878) < 1e-12)
        #expect(abs(total / power / shift - 3.76740231852206) < 1e-11)
    }

    // Inputs from the .NET PartialMean_MatchesASum test. Integrate δ Φ(δ - xS) + φ(xS - δ)
    // against the density of S at 48 decimal digits to obtain the expected values.
    @Test func partialMeansAboveTheCutoff() throws {
        let cases: [(degrees: Double, shift: Double, cutoff: Double, expected: Double)] = [
            (1, 0.7, 12.7, 0.08431245395259743),
            (9, -1, 2, 0.006288955651352777),
            (126, 2.8, 1.98, 2.5043811712204837),
            (1e6, 0.1, 1.96, 0.07388491743354157),
        ]
        for (degrees, shift, cutoff, expected) in cases {
            let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: degrees, noncentrality: shift)
            let probability = statistic.upperProbability(cutoff)
            #expect(abs(statistic.partialMean(above: cutoff, probability: probability) / expected - 1) < 1e-13)
        }
    }

    // The .NET PlannedTTestTests give the mean estimate divided by the size of
    // the true effect. These one-sided tests only find results in the wrong direction.
    @Test func meanOfRareSignificantEstimates() throws {
        let cases: [(degrees: Double, shift: Double, expected: Double)] = [
            (1, -0.1, 12.10070602876592),
            (1, -1e6, 1.999999999993988e-12),
            (20, -8, 0.1739585914256052),
            (20, -40, 0.01230884155118814),
            (5412, -36.8, 0.05359697591493612),
            (1e6, -1e4, 0.0001940948932224789),
            (1e15, -12, 0.1692400361452261),
        ]
        for (degrees, shift, expected) in cases {
            let critical = try StudentTDistribution(degreesOfFreedom: degrees).upperQuantile(0.025)
            let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: degrees, noncentrality: shift)
            let ratio = statistic.meanAbove(critical) / abs(shift)
            #expect(abs(ratio - expected) <= 1e-13 * expected, "shift \(shift), got \(ratio)")
            if shift == -40 {
                #expect(statistic.upperProbability(critical) == 0)
                #expect(statistic.partialMean(above: critical, probability: 0) == 0)
            }
        }
    }

    @Test func zeroShiftUsesStudentT() throws {
        for degrees in [0.01, 1, 3.9, 4, 30, 126, 1e15] {
            let central = try StudentTDistribution(degreesOfFreedom: degrees)
            let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: degrees, noncentrality: 0)
            for x in [-1e200, -4, 0, 0.1, 2, 1e200] {
                #expect(statistic.density(x) == central.density(x))
                #expect(statistic.logDensity(x) == central.logDensity(x))
                #expect(statistic.cumulativeProbability(x) == central.cumulativeProbability(x))
                #expect(statistic.upperProbability(x) == central.upperProbability(x))
            }
            for p in [1e-300, 0.025, 0.5, 0.9] {
                #expect(try statistic.quantile(p) == central.quantile(p))
                #expect(try statistic.upperQuantile(p) == central.upperQuantile(p))
            }
        }
    }

    @Test func oppositeShiftsExchangeTails() throws {
        for degrees in [0.01, 1, 3.9, 4, 30, 126, 1e15] {
            let right = try NoncentralStudentTDistribution(degreesOfFreedom: degrees, noncentrality: 2.3)
            let left = try NoncentralStudentTDistribution(degreesOfFreedom: degrees, noncentrality: -2.3)
            for x in [-4.0, -0.2, 0, 1, 2.3, 50] {
                #expect(right.upperProbability(x) == left.cumulativeProbability(-x))
                #expect(right.cumulativeProbability(x) == left.upperProbability(-x))
                #expect(right.density(x) == left.density(-x))
                #expect(right.logDensity(x) == left.logDensity(-x))
            }
            for p in [0.001, 0.1, 0.5, 0.95] {
                #expect(try right.upperQuantile(p) == -left.quantile(p))
            }
        }
    }

    @Test func inverseKeepsSmallProbabilitiesInEachTail() throws {
        let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: 126, noncentrality: 2.5)
        for p in [1e-300, 1e-50, 0.025, 0.5, 0.9] {
            let low = try statistic.quantile(p)
            let high = try statistic.upperQuantile(p)
            #expect(abs(statistic.cumulativeProbability(low) / p - 1) < 1e-12)
            #expect(abs(statistic.upperProbability(high) / p - 1) < 1e-12)
            if p < 1e-20 {
                #expect(statistic.upperProbability(low) == 1)
                #expect(statistic.cumulativeProbability(high) == 1)
            }
        }
    }

    @Test func smallestProbabilitySurvivesIntegration() throws {
        let p = Double.leastNonzeroMagnitude
        let right = try NoncentralStudentTDistribution(degreesOfFreedom: 2, noncentrality: -20)
        let left = try NoncentralStudentTDistribution(degreesOfFreedom: 2, noncentrality: 20)
        // For ν = 2, S² is exponential with mean 1. At large x the upper tail is
        // E[max(Z - 20, 0)²] / x² to double precision. The moment is 401 Φ(-20) - 20 φ(20).
        let x = 1.659064309297522e116
        #expect(abs(try right.upperQuantile(p) / x - 1) < 1e-13)
        #expect(right.upperProbability(x) == p)
        #expect(left.cumulativeProbability(-x) == p)
    }

    @Test func quantilesNearTheMedianForTinyShifts() throws {
        for shift in [-1e-20, 1e-20, 1e-10] {
            let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: 1, noncentrality: shift)
            #expect(try statistic.quantile(0.5) == statistic.upperQuantile(0.5))
            // At one degree of freedom the density at zero is φ(δ) √(2/π).
            // The terms beyond the linear ones are negligible at these shifts.
            let median = shift * sqrt(Double.pi / 2)
            for p in [(0.5).nextDown, 0.5, (0.5).nextUp] {
                let distance = (p - 0.5) * .pi
                let low = try statistic.quantile(p)
                let high = try statistic.upperQuantile(p)
                #expect(abs(low / (median + distance) - 1) < 1e-14)
                #expect(abs(high / (median - distance) - 1) < 1e-14)
                #expect(statistic.cumulativeProbability(low) == p)
                #expect(statistic.upperProbability(high) == p)
            }
        }

        // At the minimum degrees of freedom the cubic term matters. Integrating
        // Φ(xS - δ) against the density of S at 52 decimal digits gives this median.
        let wide = try NoncentralStudentTDistribution(degreesOfFreedom: 0.01, noncentrality: 1e-6)
        #expect(abs(try wide.quantile(0.5) / 8.034014879677957e-6 - 1) < 1e-14)
    }

    @Test func quantilesOnEitherSideOfZero() throws {
        let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: 7, noncentrality: 2)
        let below = NormalDistribution.standard.cumulativeProbability(-2)
        #expect(statistic.cumulativeProbability(0) == below)
        #expect(abs(try statistic.quantile(below)) < 1e-14)
        for change in [1e-3, 1e-8, 1e-12] {
            let distance = below * change / statistic.density(0)
            let tolerance = 0.01 * distance + 1e-15
            #expect(abs(try statistic.quantile(below * (1 + change)) - distance) < tolerance)
            #expect(abs(try statistic.quantile(below * (1 - change)) + distance) < tolerance)
        }
    }

    @Test func probabilityAcrossAShortIntervalAtTheLargestShift() throws {
        let shift = 1e15
        let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: 1e15, noncentrality: shift)
        // The density changes by less than one part in 10^13 across this interval.
        // Its integral must agree with the change in the upper tail.
        let area = statistic.upperProbability(shift - 0.25) - statistic.upperProbability(shift + 0.25)
        #expect(abs(area - 0.5 * statistic.density(shift)) < 1e-14)
    }

    // NoncentralStudentTDistributionTests in .NET includes points where successive
    // sums can agree to ten digits before they have converged.
    @Test func tailsWhenEarlySumsAgreeByChance() throws {
        let cases: [(Double, Double, Double, Double)] = [
            (2, 0.016285, 1.010676, 0.786392923543966475),
            (2.5536395116378654, 0.07305585647609823, -0.8578348422049858, 0.211401585032384439),
            (3, 3, -0.1564148434, 0.000849166199927678331),
            (2, 2.7, -0.2927248339, 0.00167060438456805189),
            (1, 1, -0.7591374076, 0.070038235988477743),
            (4, 5.74573004762963, 2.7764451052, 0.0140900502445692805),
        ]
        for (degrees, shift, x, expected) in cases {
            let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: degrees, noncentrality: shift)
            #expect(abs(statistic.cumulativeProbability(x) / expected - 1) < 1e-14, "x = \(x)")
        }
    }

    @Test func momentsAtTheLimitsOfTheirFormulas() throws {
        let nearOne = try NoncentralStudentTDistribution(degreesOfFreedom: 1.00000001, noncentrality: 1)
        #expect(abs(nearOne.mean / 79788457.5171922787 - 1) < 2e-15)
        #expect(nearOne.variance == .infinity)
        for (degrees, expected) in [
            (40.0, 13.4349362380133258), (59.9, 9.04001306655990912), (60, 9.02575168100125069),
        ] {
            let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: degrees, noncentrality: 30)
            #expect(abs(statistic.variance / expected - 1) < 5e-14)
        }
    }

    @Test func invalidInputsAndEndpoints() throws {
        for value in [Double.nan, .infinity, -.infinity, 0.01.nextDown, 1e15.nextUp] {
            #expect(throws: DistributionError.invalidDegreesOfFreedom) {
                try NoncentralStudentTDistribution(degreesOfFreedom: value, noncentrality: 1)
            }
        }
        for value in [Double.nan, .infinity, -.infinity, -1e15.nextUp, 1e15.nextUp] {
            #expect(throws: DistributionError.invalidNoncentrality) {
                try NoncentralStudentTDistribution(degreesOfFreedom: 1, noncentrality: value)
            }
        }
        for shift in [-1e15, 1e15] {
            let limit = try NoncentralStudentTDistribution(degreesOfFreedom: 1, noncentrality: shift)
            #expect(limit.noncentrality == shift)
        }
        let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: 5, noncentrality: 2)
        for inverse in [statistic.quantile, statistic.upperQuantile] {
            for p in [-Double.infinity, 0.0.nextDown, 1.0.nextUp, .infinity] {
                #expect(throws: DistributionError.invalidProbability) { try inverse(p) }
            }
            #expect(try inverse(.nan).isNaN)
        }
        #expect(try statistic.quantile(0) == -.infinity)
        #expect(try statistic.quantile(1) == .infinity)
        #expect(try statistic.upperQuantile(0) == .infinity)
        #expect(try statistic.upperQuantile(1) == -.infinity)
        for x in [-Double.infinity, .infinity] {
            #expect(statistic.density(x) == 0)
            #expect(statistic.logDensity(x) == -.infinity)
            #expect(statistic.cumulativeProbability(x) == (x < 0 ? 0 : 1))
            #expect(statistic.upperProbability(x) == (x < 0 ? 1 : 0))
        }
        for evaluate in [
            statistic.density, statistic.logDensity, statistic.cumulativeProbability, statistic.upperProbability,
        ] {
            #expect(evaluate(.nan).isNaN)
        }
    }
}
