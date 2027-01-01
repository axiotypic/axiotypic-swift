import AxiotypicStatistics
import Foundation
import Testing

struct DistributionTests {
    @Test func rejectsInvalidParameters() {
        for value in [Double.nan, .infinity, -.infinity] {
            #expect(throws: DistributionError.invalidMean) {
                try NormalDistribution(mean: value, standardDeviation: 1)
            }
            #expect(throws: DistributionError.invalidLocation) {
                try StudentTDistribution(degreesOfFreedom: 1, location: value)
            }
        }
        for value in [Double.nan, .infinity, -.infinity, -1, 0] {
            #expect(throws: DistributionError.invalidStandardDeviation) {
                try NormalDistribution(mean: 0, standardDeviation: value)
            }
            #expect(throws: DistributionError.invalidScale) {
                try StudentTDistribution(degreesOfFreedom: 1, scale: value)
            }
        }
        for value in [Double.nan, .infinity, -.infinity, 0.01.nextDown, 1e15.nextUp] {
            #expect(throws: DistributionError.invalidDegreesOfFreedom) {
                try StudentTDistribution(degreesOfFreedom: value)
            }
        }
    }

    @Test func recognizesEndpointsAndInvalidProbabilities() throws {
        let normal = try NormalDistribution(mean: 3, standardDeviation: 7)
        let student = try StudentTDistribution(degreesOfFreedom: 4, location: 3, scale: 7)
        for inverse in [normal.quantile, normal.upperQuantile, student.quantile, student.upperQuantile] {
            for p in [-Double.infinity, 0.0.nextDown, 1.0.nextUp, .infinity] {
                #expect(throws: DistributionError.invalidProbability) { try inverse(p) }
            }
            #expect(try inverse(.nan).isNaN)
            #expect(try inverse(0.5) == 3)
        }
        for inverse in [normal.quantile, student.quantile] {
            #expect(try inverse(0) == -.infinity)
            #expect(try inverse(1) == .infinity)
        }
        for inverse in [normal.upperQuantile, student.upperQuantile] {
            #expect(try inverse(0) == .infinity)
            #expect(try inverse(1) == -.infinity)
        }
        for density in [normal.density, student.density] {
            #expect(density(.nan).isNaN)
            #expect(density(.infinity) == 0 && density(-.infinity) == 0)
        }
        for logDensity in [normal.logDensity, student.logDensity] {
            #expect(logDensity(.nan).isNaN)
            #expect(logDensity(.infinity) == -.infinity && logDensity(-.infinity) == -.infinity)
        }
        for lower in [normal.cumulativeProbability, student.cumulativeProbability] {
            #expect(lower(.nan).isNaN)
            #expect(lower(-.infinity) == 0 && lower(3) == 0.5 && lower(.infinity) == 1)
        }
        for upper in [normal.upperProbability, student.upperProbability] {
            #expect(upper(.nan).isNaN)
            #expect(upper(-.infinity) == 1 && upper(3) == 0.5 && upper(.infinity) == 0)
        }
    }

    @Test func smallUpperTailsSurviveRounding() throws {
        let normal = NormalDistribution.standard
        let student = try StudentTDistribution(degreesOfFreedom: 10)
        let p = 1e-300
        let z = try normal.upperQuantile(p)
        let t = try student.upperQuantile(p)
        #expect(normal.cumulativeProbability(z) == 1)
        #expect(student.cumulativeProbability(t) == 1)
        #expect(abs(normal.upperProbability(z) / p - 1) < 1e-12)
        #expect(abs(student.upperProbability(t) / p - 1) < 1e-12)
    }

    @Test func normalUsesTheSuppliedUnits() throws {
        let normal = try NormalDistribution(mean: 50, standardDeviation: 10)
        #expect(abs(normal.density(50) - 0.03989422804014327) < 1e-16)
        #expect(abs(normal.upperProbability(70) - 0.02275013194817921) < 1e-16)
        #expect(abs(try normal.quantile(0.95) - 66.44853626951472) < 1e-12)
        #expect(abs(try normal.upperQuantile(0.95) - 33.55146373048528) < 1e-12)
    }

    @Test func normalDistinguishesTheProbabilitiesNextToHalf() throws {
        let normal = NormalDistribution.standard
        for p in [Double(0.5).nextDown, 0.5.nextUp] {
            #expect(try normal.upperProbability(normal.upperQuantile(p)) == p)
            #expect(try normal.cumulativeProbability(normal.quantile(p)) == p)
        }
    }

    @Test func normalRetainsPrecisionBeforeUnderflow() {
        let normal = NormalDistribution.standard
        let tail = 6.105738376268699e-295
        let density = 1.2686668607042955e-276
        // The .NET normal reference tests allow six times the unit roundoff.
        let limit = 3 * Double.ulpOfOne
        #expect(abs(normal.upperProbability(36.686) - tail) <= limit * tail)
        #expect(abs(normal.density(35.619) - density) <= limit * density)
    }

    // Examples from the .NET DistributionTests and HalfAndMovedDistributionTests.
    @Test func normalLogDensityRoundsOnlyAfterSquaring() throws {
        let deviation = 5.273843307431499e-139
        let inside = try NormalDistribution(mean: 1, standardDeviation: deviation)
        let outside = try NormalDistribution(mean: 0, standardDeviation: deviation)
        #expect(inside.logDensity(1e16) == -Double.greatestFiniteMagnitude)
        #expect(outside.logDensity(1e16) == -.infinity)
        let far = try NormalDistribution(mean: -1.6859203942674795e308, standardDeviation: 1.5419610696256306e154)
        #expect(far.logDensity(1.2378696763491732e308) == -Double.greatestFiniteMagnitude)
    }

    @Test func largeDistancesCanGiveFiniteResults() throws {
        let normal = try NormalDistribution(mean: -1e308, standardDeviation: 1e308)
        #expect(normal.upperProbability(1e308) == NormalDistribution.standard.upperProbability(2))
        #expect(abs(try normal.upperQuantile(0.025) / 9.599639845400541e307 - 1) < 1e-14)
        let cauchy = try StudentTDistribution(degreesOfFreedom: 1, location: -1e308, scale: 1e308)
        #expect(abs(cauchy.upperProbability(1e308) - atan(0.5) / .pi) < 1e-15)
        let student = try StudentTDistribution(degreesOfFreedom: 0.01, location: -1e308, scale: 0.001)
        #expect(abs(student.upperProbability(1e308) / 0.0003740822783612856 - 1) < 1e-13)
        let narrow = try StudentTDistribution(degreesOfFreedom: 0.01, scale: 0.01)
        #expect(abs(try narrow.upperQuantile(0.0004) / 2.4645879480553887e306 - 1) < 1e-12)
    }

    @Test func subnormalProbabilitiesKeepTheirQuantiles() throws {
        let small = try StudentTDistribution(degreesOfFreedom: 3)
        let large = try StudentTDistribution(degreesOfFreedom: 3000)
        #expect(abs(try small.upperQuantile(.leastNonzeroMagnitude) / 6.06576197793985826e107 - 1) < 1e-13)
        #expect(abs(try large.upperQuantile(1e-320) / 43.4557594459184148 - 1) < 1e-13)
    }

    @Test func cauchyAgreesWithItsClosedForm() throws {
        let cauchy = try StudentTDistribution(degreesOfFreedom: 1)
        // Near the median, 0.5 - p gives the small angle directly.
        for p in [Double(0.5).nextDown, 0.5 - 1e-13, 0.4999, 0.4, 0.26, 0.24] {
            let expected = tan(.pi * (0.5 - p))
            #expect(abs(try cauchy.upperQuantile(p) / expected - 1) < 2e-14)
        }
        #expect(abs(try cauchy.upperQuantile(1e-300) / (1e300 / .pi) - 1) < 5e-14)
    }

    // Integrate the t density at 65 decimal digits, using the exact Double inputs.
    // Near the median, rounding the tail before subtracting it from 0.5 loses digits.
    @Test func studentQuantilesNearTheMedianWithFewDegreesOfFreedom() throws {
        let student = try StudentTDistribution(degreesOfFreedom: 0.01)
        let other = try StudentTDistribution(degreesOfFreedom: 0.015)
        #expect(abs(try student.upperQuantile(0.494) / 0.15293032669167708 - 1) < 1e-14)
        #expect(abs(try student.quantile(0.488) / -0.5654418535856735 - 1) < 2e-14)
        #expect(abs(try other.upperQuantile(0.493) / 0.13374050695377335 - 1) < 1e-14)
    }

    @Test func studentTailsWithManyDegreesOfFreedom() throws {
        let student = try StudentTDistribution(degreesOfFreedom: 1e6)
        let other = try StudentTDistribution(degreesOfFreedom: 1e9)
        #expect(abs(student.upperProbability(1.437) / 0.07535915320712822 - 1) < 8e-15)
        #expect(abs(other.cumulativeProbability(-1.467) / 0.07118802783098892 - 1) < 8e-15)
    }

    @Test func scaleCanBringADensityBackIntoRange() throws {
        let normal = try NormalDistribution(mean: 0, standardDeviation: 1e-300)
        #expect(abs(normal.density(4e-299) / 1.4632702508383808e-48 - 1) < 5e-13)
        let smallest = Double.leastNonzeroMagnitude
        let narrow = try NormalDistribution(mean: 0, standardDeviation: 20 * smallest)
        #expect(abs(narrow.density(1070 * smallest) / 1.1923534138593848e-300 - 1) < 5e-14)
        let cauchy = try StudentTDistribution(degreesOfFreedom: 1, scale: .leastNonzeroMagnitude)
        // At 2^40 scales, 1 + t² rounds to 2^80. The density is 2^(1074 - 80) / π.
        let expected = 0x1p994 / Double.pi
        #expect(abs(cauchy.density(Double.leastNonzeroMagnitude * 0x1p40) / expected - 1) < 5e-14)
    }

    @Test(arguments: [0.01, 0.1, 1, 2, 10, 24, 1500, 1e15])
    func studentQuantilesInvertBothTails(degrees: Double) throws {
        let student = try StudentTDistribution(degreesOfFreedom: degrees)
        for p in [1e-300, 0.001, 0.25, 0.5.nextDown, 0.5.nextUp, 0.75, 0.975, 1.0.nextDown] {
            let lower = try student.quantile(p)
            let upper = try student.upperQuantile(p)
            #expect(lower == -upper)
            if p == 1e-300 && degrees <= 0.1 {
                #expect(lower == -.infinity)
            } else if p == 1.0.nextDown && degrees == 0.01 {
                #expect(lower == .infinity)
            } else {
                #expect(lower.isFinite)
                #expect(abs(student.cumulativeProbability(lower) / p - 1) < 1e-12)
                #expect(abs(student.upperProbability(upper) / p - 1) < 1e-12)
            }
        }
    }
}
