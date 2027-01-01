@testable import AxiotypicStatistics
import Foundation
import Testing

// The finite intervals, functions and tolerances used by RootFindingReferenceTests
// and IntegrationReferenceTests in axiotypic-dotnet.
struct PlanningNumericsTests {
    private struct Roots: Decodable {
        let cases: [Root]

        struct Root: Decodable {
            let name: String
            let lower, upper, brentq: Double
            let coefficients: [Double]?
            let numpy: Double?

            func value(_ x: Double) -> Double {
                if let coefficients { return coefficients.reduce(0) { $0 * x + $1 } }
                switch name {
                case "fixed-point": return cos(x) - x
                case "oscillation": return cos(9 * x) - x
                case "lambert": return x * exp(x) - 1
                case "sine": return sin(x)
                case "log": return log(x) - 1
                case "negative-log": return exp(x) - 1e-12
                case "saturated": return tanh(1000 * x) + 0.5
                case "arctangent": return atan(x) - 1.56
                case "flat": return pow(x - 1.0 / 3, 3)
                case "large-position": return pow(x / 1e180, 2) - 2
                case "small-position": return pow(x / 1e-180, 2) - 2
                default: return .nan
                }
            }
        }
    }

    @Test func sharedBrentRoots() throws {
        let file: Roots = try loadReference("root_finding.json")
        #expect(file.cases.count == 23)
        for row in file.cases {
            let bracket = try brentBracket(
                from: row.lower, to: row.upper, absoluteTolerance: 1e-250, relativeTolerance: 1e-14, row.value)
            let x = bracket.upperBound
            let tolerance = 1e-250 + 1e-14 * abs(x)
            #expect(bracket.upperBound - bracket.lowerBound <= tolerance)
            #expect((row.lower...row.upper).contains(x))
            #expect(abs(row.brentq - x) <= 2 * tolerance, "SciPy: \(row.name)")
            if let numpy = row.numpy {
                #expect(abs(numpy - x) <= 3 * tolerance, "NumPy: \(row.name)")
            }
        }
    }

    private struct Integrals: Decodable {
        let integrals, breakpointIntegrals: [Integral]

        struct Integral: Decodable {
            let name: String
            let lower, upper: Double?
            let points: [Double]?
            let expected, scipy, scipyError: Double

            func value(_ x: Double) -> Double {
                switch name {
                case "exponential": exp(x)
                case "sine": sin(x)
                case "normal": exp(-x * x)
                case "oscillating": sin(137 * x)
                case "peak": 1 / (1 + 10000 * (x - 0.37) * (x - 0.37))
                case "corner": abs(x - 0.3)
                case "root": sqrt(x)
                case "inverse-root": 1 / sqrt(x)
                case "log": log(x)
                case "beta": sqrt(x * (1 - x)) * (1 - x)
                case "steps": x < 0.3 ? 1 : x < 0.7 ? 5 : -2
                case "corners": abs(x - 0.3) + abs(x - 0.7)
                case "interior-log": log(abs(x - 0.3))
                case "interior-root": 1 / sqrt(abs(x))
                case "far-peak": exp(-pow(x - 1000, 2))
                case "two-peaks": exp(-pow(x - 1000, 2)) + exp(-pow(x - 2200, 2))
                default: .nan
                }
            }
        }
    }

    @Test func sharedFiniteIntegrals() throws {
        let file: Integrals = try loadReference("integration.json")
        var checked = 0
        for row in file.integrals + file.breakpointIntegrals {
            guard let lower = row.lower, let upper = row.upper else { continue }
            let points = row.points ?? []
            let fit = try GaussKronrod.integrate(
                from: lower, to: upper, breakpoints: points, absoluteTolerance: 1e-11, row.value)
            let reverse = try GaussKronrod.integrate(
                from: upper, to: lower, breakpoints: points, absoluteTolerance: 1e-11, row.value)
            #expect(fit.value == -reverse.value)
            #expect(fit.error == reverse.error)
            let tolerance = max(1e-11, abs(fit.value) * 1e-11)
            #expect((0...tolerance).contains(fit.error))
            #expect(abs(row.expected - fit.value) <= tolerance, "\(row.name)")
            #expect(abs(row.scipy - fit.value) <= tolerance + row.scipyError, "\(row.name)")
            if row.points == nil {
                #expect(abs(row.expected - fit.value) <= 4 * fit.error + 1e-14, "\(row.name)")
            }
            checked += 1
        }
        #expect(checked == 16)
    }

    @Test func numericalFailuresDoNotProducePlans() {
        #expect(throws: PlanningError.noConvergence) { try brentBracket(from: 0, to: 1) { $0 + 1 } }
        #expect(throws: PlanningError.noConvergence) { try GaussKronrod.integrate(from: 0, to: 1) { _ in .nan } }
    }
}
