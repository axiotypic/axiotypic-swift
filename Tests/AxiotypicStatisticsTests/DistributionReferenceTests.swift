import AxiotypicStatistics
import Foundation
import Testing

private protocol Distribution {
    func density(_ x: Double) -> Double
    func logDensity(_ x: Double) -> Double
    func cumulativeProbability(_ x: Double) -> Double
    func upperProbability(_ x: Double) -> Double
    func quantile(_ p: Double) throws -> Double
    func upperQuantile(_ p: Double) throws -> Double
}

extension NormalDistribution: Distribution {}
extension StudentTDistribution: Distribution {}

struct DistributionPoint: Decodable {
    let argument, density, logDensity, lower, upper: Double
}

private struct ReferenceFile: Decodable {
    let distributions: [Reference]

    struct Reference: Decodable {
        let name: String
        let points: [DistributionPoint]
        let logDensities: [LogDensity]
        let quantiles: [Quantile]
    }

    struct LogDensity: Decodable {
        let argument, logDensity: Double
    }

    struct Quantile: Decodable {
        let probability, value, slope: Double
        let upper: Bool
    }
}

/// Uses the same error bounds as DistributionReferenceTests in axiotypic-dotnet.
struct DistributionReferenceTests {
    private let step = Double.ulpOfOne / 2

    func load<File: Decodable>(_ name: String) throws -> File {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "test-data/axiotypic-dotnet/\(name)"))
        return try JSONDecoder().decode(File.self, from: data)
    }

    @Test func matchesSharedDistributions() throws {
        let file: ReferenceFile = try load("distributions.json")
        var checked = 0
        for reference in file.distributions {
            let parts = reference.name.split(separator: " ")
            switch parts.first {
            case "Normal":
                try check(NormalDistribution.standard, reference)
            case "StudentT", "MovedStudentT":
                let values = try parts.dropFirst().map { try #require(Double($0)) }
                let moved = parts.first == "MovedStudentT"
                try #require(values.count == (moved ? 3 : 1))
                let student = try StudentTDistribution(
                    degreesOfFreedom: values[0], location: moved ? values[1] : 0, scale: moved ? values[2] : 1)
                try check(student, reference)
            default:
                continue
            }
            checked += 1
        }
        #expect(checked == 19)
    }

    private func check(_ distribution: any Distribution, _ reference: ReferenceFile.Reference) throws {
        let name = reference.name
        try #require(!reference.points.isEmpty && !reference.quantiles.isEmpty, "\(name)")
        try #require(reference.logDensities.count >= 17, "\(name)")
        let location = (distribution as? StudentTDistribution)?.location ?? 0
        for point in reference.points {
            let x = point.argument
            let tail = min(point.lower, point.upper)
            // The effect of rounding x grows with the density relative to the smaller tail.
            let condition = 2 * max(abs(x), abs(x - location)) * point.density / tail
            let steps = name == "Normal" ? 6 : limit(tail) + condition
            close(distribution.cumulativeProbability(x), point.lower, steps, "\(name) lower at \(x)")
            close(distribution.upperProbability(x), point.upper, steps, "\(name) upper at \(x)")
            close(distribution.density(x), point.density, steps, "\(name) density at \(x)")
            checkLogDensity(distribution.logDensity(x), point.logDensity, name, x)
        }
        for point in reference.logDensities {
            checkLogDensity(distribution.logDensity(point.argument), point.logDensity, name, point.argument)
        }
        for entry in reference.quantiles {
            let p = entry.probability
            let value = try entry.upper ? distribution.upperQuantile(p) : distribution.quantile(p)
            // Near the center the inverse uses the area between the center and the value.
            let slope = p > 0.25 ? entry.slope * (2 * p / (1 - 2 * p)) : entry.slope
            let steps = limit(p) / slope + 16
            try #require(steps < 1e5)
            close(value, entry.value, steps, "\(name) quantile at \(p), upper \(entry.upper)")

            // A rounded quantile can magnify the error in the probability by the local slope.
            let recovered =
                entry.upper ? distribution.upperProbability(value) : distribution.cumulativeProbability(value)
            close(recovered, p, limit(p) + steps * entry.slope, "\(name) inverse at \(p), upper \(entry.upper)")
        }
    }

    func limit(_ p: Double) -> Double {
        64 + 4 * abs(log(p))
    }

    func close(_ actual: Double, _ expected: Double, _ steps: Double, _ context: String, scale: Double = 0) {
        let tolerance = steps * step * (scale + abs(expected))
        #expect(tolerance.isFinite && abs(actual - expected) <= tolerance, "\(context): \(actual) vs \(expected)")
    }

    private func checkLogDensity(_ actual: Double, _ expected: Double, _ name: String, _ x: Double) {
        close(actual, expected, 32, "\(name) log density at \(x)", scale: 1)
    }
}
