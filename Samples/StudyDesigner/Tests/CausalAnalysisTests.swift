import Foundation
import Testing

struct CausalAnalysisTests {
    @Test func tutoringComparesAllChoices() async throws {
        struct Examples: Decodable {
            let analyses: [Example]
            struct Example: Decodable {
                let name: String
                let study: SavedStudy
            }
        }
        let examples: Examples = try readStudyCases("study-designer-graphs")
        let tutoring = try #require(examples.analyses.first { $0.name == "tutoring" })
        let inputs = try GraphFile.read(JSONEncoder().encode(tutoring.study)).inputs
        let analysis = try await CausalAnalyst().analyze(inputs)
        #expect(analysis.hasAllChoices)
        #expect(analysis.choices.count == 32)
        let best = try #require(analysis.best)
        #expect(best.adjusted == [0, 1])
        #expect(best.peopleNeeded == 132)
        #expect(abs(try #require(best.power) - 0.8511812558921722) < 1e-9)
        let grade = try #require(analysis.choices.first { $0.adjusted == [0] })
        #expect(grade.peopleNeeded == 178)
        let none = try #require(analysis.choices.first { $0.adjusted.isEmpty })
        #expect(abs(try #require(analysis.effect) - 0.20) < 1e-12)
        #expect(abs(try #require(none.finds) - 0.36) < 1e-12)
        #expect(!none.isValid)
        #expect(none.peopleNeeded == nil)
    }

    private func study(_ content: String) throws -> CausalInputs {
        try GraphFile.read(Data("dag { T [e] Y [o] \(content) }".utf8)).inputs
    }

    @Test func enumeratesTenVariablesAndKeepsTiesInOrder() async throws {
        let inputs = try study("A B C D E F G H I J T -> Y").applying(.effect(0, 1, 0))
        let analysis = try await CausalAnalyst().analyze(inputs)
        #expect(analysis.hasAllChoices)
        #expect(analysis.choices.count == 1024)
        #expect(Set(analysis.choices.map(\.adjusted)).count == 1024)
        #expect(analysis.choices.allSatisfy { $0.isValid && $0.noSize == .noEffect })
        #expect(analysis.choices.prefix(4).map(\.adjusted) == [[], [2], [3], [4]])
        #expect(analysis.choices.dropFirst(11).prefix(4).map(\.adjusted) == [[2, 3], [2, 4], [3, 4], [2, 5]])
        #expect(analysis.hasAllPredictions)
    }

    @Test func comparesFiftyMinimalSetsAndTheOptimalSet() async throws {
        // Each of six paths T <- A -> B -> Y needs A or B. The 64 minimal sets exceed the limit.
        let ids = (0..<12).map { GraphVariable(id: $0, name: "V\($0)", x: 0, y: 0) }
        let cause = GraphVariable(id: 20, name: "T", x: 0, y: 0)
        let outcome = GraphVariable(id: 30, name: "Y", x: 0, y: 0)
        var arrows = [GraphArrow(from: 20, to: 30, effect: 0.2)]
        for a in stride(from: 0, to: 12, by: 2) {
            arrows.append(GraphArrow(from: a, to: 20, effect: 0.2))
            arrows.append(GraphArrow(from: a, to: a + 1, effect: 0.2))
            arrows.append(GraphArrow(from: a + 1, to: 30, effect: 0.2))
        }
        let graph = try StudyGraph(variables: ids + [outcome, cause], arrows: arrows)
        let inputs = try CausalInputs(graph: graph, cause: 20, outcome: 30, adjusted: [0, 1])
        let analysis = try await CausalAnalyst().analyze(inputs)
        #expect(!analysis.hasAllChoices)
        #expect(analysis.choiceCount == 4096)
        let optimal = [1, 3, 5, 7, 9, 11]
        #expect(analysis.best?.adjusted == optimal)
        let minimal = (0..<50).map { mask in
            (0..<6).map { i in 2 * i + ((mask >> (5 - i)) & 1) }
        }
        let singles = (0..<12).map { [$0] }
        let expected = singles + [[], [0, 1], Array(0..<12), optimal] + minimal
        #expect(analysis.choices.count == expected.count)
        #expect(Set(analysis.choices.map(\.adjusted)) == Set(expected))
        #expect(analysis.choices.filter { !$0.isValid }.map(\.adjusted) == [[]] + singles + [[0, 1]])
        #expect(analysis.current.adjusted == [0, 1])
    }

    @Test func limitsPredictionsAndRemovesDuplicateChoices() async throws {
        let inputs = try study("A B C D E F G H I J K L M")
        let analysis = try await CausalAnalyst().analyze(inputs)
        #expect(!analysis.hasAllChoices)
        #expect(analysis.choices.count == 14)
        #expect(!analysis.hasAllPredictions)
        #expect(analysis.predictions.count == 100)
    }

    @Test func unbiasedNumberDoesNotProveValidity() async throws {
        let inputs = try study("A -> T A -> Y T -> Y").applying(.effect(2, 1, 0))
        let analysis = try await CausalAnalyst().analyze(inputs)
        #expect(analysis.current.finds == analysis.effect)
        #expect(analysis.current.noSize == .biased)
        #expect(analysis.mainFault?.fix == 2)
        #expect(analysis.best?.adjusted == [2])
        #expect(analysis.effectArrows == [GraphArrow(from: 0, to: 1, effect: 0.2)])
    }

    @Test func refusesNumbersButKeepsGraphChecks() async throws {
        let inputs = try study("T -> Y -> R R [adjusted]").applying(.effect(0, 1, 0.9995))
        let analyst = CausalAnalyst()
        let analysis = try await analyst.analyze(inputs)
        #expect(analysis.impossible?.variable == inputs.outcome)
        #expect(analysis.effect == nil)
        #expect(analysis.current.faults.first?.kind == .result)
        #expect(analysis.best?.isValid == true)
        #expect(
            analysis.choices.allSatisfy {
                $0.finds == nil && $0.spread == nil && $0.power == nil && $0.peopleNeeded == nil
            })
        let feasible = try await analyst.analyze(inputs.applying(.effect(0, 1, 0.9994)))
        #expect(feasible.impossible == nil)
        #expect(feasible.best?.peopleNeeded == 4)
    }

    @Test func searchChecksBothEndpointsAndDirection() throws {
        let strong = RegressionTest(spread: 0.03, adjusted: 3)
        #expect(try strong.findSize(target: 0.8, effect: 1).size == 7)
        let test = RegressionTest(spread: 1, adjusted: 2)
        let target = try test.power(size: 100_000, effect: 0.005)
        #expect(try test.findSize(target: target, effect: 0.005, largestSize: 100_000).size == 100_000)
        #expect(try test.findSize(target: target.nextUp, effect: 0.005, largestSize: 100_000).size == nil)
    }

    @Test func randomizedPathsStillCancel() async throws {
        let inputs = try study("U [latent] U -> {T Y} T -> M -> Y T -> Y")
            .applying(.effect(0, 3, 0.3)).applying(.effect(3, 1, 0.3)).applying(.effect(0, 1, -0.09))
        let analyst = CausalAnalyst()
        let original = try await analyst.analyze(inputs)
        let random = try #require(original.remedies.first { $0.isRandom })
        let changed = try await analyst.analyze(random.inputs)
        #expect(abs(try #require(changed.effect)) < 1e-15)
        #expect(changed.current.noSize == .noEffect)
    }

    @Test func hiddenCausesAndMovedRemedies() async throws {
        let inputs = try study("A [latent] B [latent] A -> {T Y} B -> {T Y} T -> Y")
        let analyst = CausalAnalyst()
        let first = try await analyst.analyze(inputs)
        #expect(!first.hasAnswer)
        #expect(first.best == nil)
        #expect(first.obstacle?.fix == nil)
        #expect(first.remedies.map(\.isRandom) == [false, true])
        let moved = try inputs.applying(.move(2, x: 0.23, y: 0.51))
        let next = try await analyst.analyze(moved)
        #expect(next.inputs == moved)
        #expect(next.remedies.map(\.choice) == first.remedies.map(\.choice))
        #expect(next.remedies.first?.inputs.graph.variables.allSatisfy(\.isMeasured) == true)
        for remedy in next.remedies {
            #expect(remedy.inputs.graph.variable(2)?.x == 0.23)
            #expect(remedy.inputs.graph.variable(2)?.y == 0.51)
        }
        let resized = try await analyst.analyze(moved.applying(.people(100)))
        #expect(resized.current.power != next.current.power)
        await #expect(throws: AnalysisError.incompleteInputs) {
            try await analyst.analyze(moved.applying(.outcome(nil)))
        }
    }

    @Test func pathsExplainObstaclesAndFixes() async throws {
        let analyst = CausalAnalyst()
        let collider = try study("A [latent] B [latent] A -> {T C} B -> {C Y} C -> T T -> Y")
        let blocked = try await analyst.analyze(collider)
        #expect(!blocked.hasAnswer)
        #expect(blocked.obstacle?.kind == .collider)
        #expect(blocked.obstacle?.sources == [2, 3])
        #expect(blocked.obstacle?.fix == nil)
        let reverse = try await analyst.analyze(study("Y -> T"))
        #expect(reverse.mainFault?.kind == .reversed)
        let downstream = try await analyst.analyze(study("T -> M -> Y M -> K K [adjusted]"))
        #expect(downstream.mainFault?.kind == .mediatorResult)
        #expect(downstream.mainFault?.sources == [2])
        #expect(downstream.mainFault?.fix == 3)
    }

    @Test func verySmallEffectsAndRoundingTies() async throws {
        let inputs = try study("T -> Y")
        let analyst = CausalAnalyst()
        let threshold = try await analyst.analyze(inputs.applying(.effect(0, 1, 1e-9)))
        #expect(threshold.current.noSize == .noEffect)
        let above = try await analyst.analyze(inputs.applying(.effect(0, 1, 1.01e-9)))
        #expect(above.current.noSize == .overLimit)

        let fewer = CausalChoice(adjusted: [], faults: [], power: 0.85, peopleNeeded: 132)
        let tied = CausalChoice(adjusted: [2], faults: [], power: 0.85 + 1e-14, peopleNeeded: 132)
        let stronger = CausalChoice(adjusted: [2], faults: [], power: 0.85 + 1e-11, peopleNeeded: 132)
        #expect(fewer.precedes(tied))
        #expect(stronger.precedes(fewer))
    }

    @Test func adjustmentRoundingAtTheEffectCutoff() async throws {
        // The coefficient left after adjusting for A is just below the cutoff in .NET.
        // A target near the test level would otherwise give a size for this tiny effect.
        let inputs = try study("A [adjusted] A -> {T Y} T -> Y")
            .applying(.effect(2, 0, 0.4))
            .applying(.effect(2, 1, 0.7))
            .applying(.effect(0, 1, 1e-9))
            .applying(.targetPercent(2.5000001))
        let analysis = try await CausalAnalyst().analyze(inputs)
        #expect(analysis.current.isValid)
        #expect(analysis.current.noSize == .noEffect)
        #expect(analysis.current.peopleNeeded == nil)
    }
}
