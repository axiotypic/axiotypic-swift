import Foundation
import Testing

struct CausalReferenceTests {
    @Test func choleskyFactors() throws {
        struct Cases: Decodable {
            let cholesky: [Matrix]
            struct Matrix: Decodable {
                let n: Int
                let a, lower: [Double]
            }
        }
        let cases: Cases = try readStudyCases("linear_algebra")
        #expect(cases.cholesky.map(\.n) == [1, 2, 5, 11, 24])
        for item in cases.cholesky {
            let matrix = stride(from: 0, to: item.a.count, by: item.n).map { Array(item.a[$0..<($0 + item.n)]) }
            let actual = try LinearModel.cholesky(matrix).flatMap { $0 }
            #expect(actual.count == item.lower.count)
            for (value, expected) in zip(actual, item.lower) {
                #expect(abs(value - expected) <= 1e-12)
            }
        }
    }

    private struct Cases: Decodable {
        let analyses: [Example]
        let tolerances: Tolerances
        struct Tolerances: Decodable {
            let effect, explained, finds, spread, power: Double
        }
    }

    private struct Example: Decodable {
        let name: String
        let study: SavedStudy
        let impossible: Impossible?
        let effect: Double?
        let current: Choice
        let choices: [Choice]?
        let predictions: [Prediction]
        let obstacle: Fault?
        let remedies: [Remedy]?

        struct Impossible: Decodable {
            let variable: String
            let explained: Double
        }
        struct Prediction: Decodable {
            let first, second: String
            let alike: [String]
        }
        struct Remedy: Decodable {
            let measure: String?
            let random: Bool
            let choice: Choice
            let arrows: [SavedStudy.Arrow]?
        }
    }

    private struct Choice: Decodable {
        let adjusted: [String]
        let valid: Bool
        let faults: [Fault]
        let finds, spread, power: Double?
        let people: Int?
        let noSize: String?
    }

    private struct Fault: Decodable {
        let kind, variable: String
        let sources: [String]
        let fix: String?
    }

    @Test func sharedGraphs() async throws {
        let cases: Cases = try readStudyCases("study-designer-graphs")
        #expect(!cases.analyses.isEmpty)
        let analyst = CausalAnalyst()
        for example in cases.analyses {
            let inputs = try GraphFile.read(JSONEncoder().encode(example.study)).inputs
            let actual = try await analyst.analyze(inputs)
            let check = Check(graph: inputs.graph, tolerance: cases.tolerances, example: example.name)
            check.number(actual.effect, example.effect, cases.tolerances.effect)
            check.number(actual.impossible?.explained, example.impossible?.explained, cases.tolerances.explained)
            #expect(actual.impossible.map { check.name($0.variable) } == example.impossible?.variable)
            check.choice(actual.current, example.current, checkReason: true)
            if let choices = example.choices {
                #expect(actual.hasAllChoices)
                #expect(actual.choices.count == choices.count)
                for (choice, expected) in zip(actual.choices, choices) {
                    check.choice(choice, expected)
                }
            }

            #expect(actual.hasAllPredictions)
            #expect(actual.predictions.count == example.predictions.count)
            for (prediction, expected) in zip(actual.predictions, example.predictions) {
                #expect(check.name(prediction.first) == expected.first)
                #expect(check.name(prediction.second) == expected.second)
                #expect(prediction.alike.map(check.name) == expected.alike)
            }
            #expect(actual.hasAnswer == (example.obstacle == nil))
            #expect((actual.obstacle == nil) == (example.obstacle == nil))
            if let obstacle = actual.obstacle, let expected = example.obstacle { check.fault(obstacle, expected) }
            let remedies = example.remedies ?? []
            #expect(actual.remedies.count == remedies.count)
            for (remedy, expected) in zip(actual.remedies, remedies) {
                #expect(remedy.isRandom == expected.random)
                #expect(remedy.measured.map(check.name) == expected.measure)
                check.choice(remedy.choice, expected.choice)
                let arrows = remedy.inputs.graph.arrows
                let expectedArrows = expected.arrows ?? example.study.arrows
                #expect(arrows.count == expectedArrows.count)
                for (arrow, wanted) in zip(arrows, expectedArrows) {
                    #expect(check.name(arrow.from) == wanted.from)
                    #expect(check.name(arrow.to) == wanted.to)
                    check.number(arrow.effect, wanted.effect, cases.tolerances.effect)
                }
                let applied = try await analyst.analyze(remedy.inputs)
                #expect(applied.hasAnswer)
                #expect(applied.current == remedy.choice)
            }
        }
    }

    private struct Check {
        let graph: StudyGraph
        let tolerance: Cases.Tolerances
        let example: String

        func name(_ id: Int) -> String { graph.variable(id)?.name ?? "" }

        func number(_ actual: Double?, _ expected: Double?, _ tolerance: Double) {
            if let actual, let expected {
                #expect(abs(actual - expected) <= tolerance, "\(example)")
            } else {
                #expect(actual == expected, "\(example)")
            }
        }

        func choice(_ actual: CausalChoice, _ expected: Choice, checkReason: Bool = false) {
            #expect(actual.adjusted.map(name) == expected.adjusted, "\(example)")
            #expect(actual.isValid == expected.valid, "\(example)")
            #expect(actual.faults.count == expected.faults.count)
            for (found, wanted) in zip(actual.faults, expected.faults) {
                fault(found, wanted)
            }
            number(actual.finds, expected.finds, tolerance.finds)
            number(actual.spread, expected.spread, tolerance.spread)
            number(actual.power, expected.power, tolerance.power)
            #expect(actual.peopleNeeded == expected.people, "\(example)")
            if checkReason { #expect(actual.noSize?.rawValue == expected.noSize, "\(example)") }
        }

        func fault(_ actual: ChoiceFault, _ expected: Fault) {
            #expect(String(describing: actual.kind) == expected.kind)
            #expect(name(actual.variable) == expected.variable)
            #expect(actual.sources.map(name) == expected.sources)
            #expect(actual.fix.map(name) == expected.fix)
            #expect(!actual.arrows.isEmpty)
        }
    }
}
