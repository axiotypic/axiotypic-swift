import AxiotypicStatistics
import Foundation
import Testing

private struct NoncentralTFile: Decodable {
    let distributions: [Reference]
    let far: [Far]

    struct Reference: Decodable {
        let name: String
        let degreesOfFreedom, noncentrality: Double
        let mean, variance: Double?
        let points: [DistributionPoint]
    }

    struct Far: Decodable {
        let degreesOfFreedom, noncentrality, argument, logDensity: Double
    }
}

// Match the error limits and exclusions in .NET NoncentralStudentTReferenceTests.
extension DistributionReferenceTests {
    @Test func matchesSharedNoncentralT() throws {
        let file: NoncentralTFile = try loadReference("noncentral_t.json")
        #expect(file.distributions.count == 27)
        for reference in file.distributions {
            let degrees = reference.degreesOfFreedom
            let distribution = try NoncentralStudentTDistribution(
                degreesOfFreedom: degrees, noncentrality: reference.noncentrality)
            let name = reference.name
            if let mean = reference.mean {
                close(distribution.mean, mean, 32, "\(name) mean")
            } else {
                #expect(distribution.mean.isNaN)
            }
            if let variance = reference.variance {
                close(distribution.variance, variance, 32, "\(name) variance")
            } else if degrees > 1 {
                #expect(distribution.variance == .infinity)
            } else {
                #expect(distribution.variance.isNaN)
            }
            try checkPoints(reference.points, distribution, name)
        }
        #expect(file.far.count >= 10)
        for point in file.far {
            let distribution = try NoncentralStudentTDistribution(
                degreesOfFreedom: point.degreesOfFreedom, noncentrality: point.noncentrality)
            #expect(point.logDensity < -700)
            close(distribution.logDensity(point.argument), point.logDensity, 32, "far log density at \(point.argument)")
        }
    }

    private func checkPoints(
        _ points: [DistributionPoint], _ distribution: NoncentralStudentTDistribution, _ name: String
    ) throws {
        var compared = 0
        for point in points {
            let x = point.argument
            let context = "\(name) at \(x)"
            let tail = min(point.lower, point.upper)
            let shift = abs(distribution.noncentrality)
            let steps = limit(tail) + 2 * max(abs(x), shift) * point.density / tail
            try #require(steps < (shift < 1e4 ? 1e6 : 1e10))
            close(distribution.cumulativeProbability(x), point.lower, steps, "\(context) lower")
            close(distribution.upperProbability(x), point.upper, steps, "\(context) upper")
            close(distribution.logDensity(x), point.logDensity, steps, "\(context) log density", scale: 1)
            if point.density > 1e-307 {
                close(distribution.density(x), point.density, steps, "\(context) density")
            }

            // Skip the inverse where many arguments share a rounded probability.
            let change = abs(x) * point.density / tail
            if change < 1e-3 { continue }
            let value = try point.lower < point.upper ? distribution.quantile(tail) : distribution.upperQuantile(tail)
            close(value, x, 16 + steps / change, "\(context) quantile")
            compared += 1
        }
        #expect(compared >= 5, "\(name)")
    }
}
