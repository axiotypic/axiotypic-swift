import Foundation
import Testing

struct FrontDoorStudyTests {
    private func study(_ arrows: String) throws -> CausalInputs {
        let file = "dag { T [e] Y [o] U [latent] U -> {T Y} \(arrows) }"
        var inputs = try GraphFile.read(Data(file.utf8)).inputs
        for arrow in inputs.graph.arrows {
            inputs = try inputs.applying(.effect(arrow.from, arrow.to, 0.3))
        }
        return inputs
    }

    @Test func hiddenCauseWithOneMeasuredIntermediate() async throws {
        let inputs = try study("T -> M -> Y")
        let result = try await CausalAnalyst().analyze(inputs)
        #expect(!result.hasAnswer)
        let answer = try #require(result.frontDoor)
        #expect(answer.carriers.map(inputs.graph.name) == ["M"])
        #expect(answer.others.isEmpty)
        #expect(abs(answer.finds - 0.09) < 1e-12)
        #expect(result.current.peopleNeeded == nil)
        #expect(result.plan(from: StudyInputs()) == nil)
        #expect(result.remedies.count == 2)
    }

    @Test func twoIntermediatesAndAnAdditionalPredictor() async throws {
        let base = try study("T -> M -> Y T -> N -> Y W -> {M Y}")
        let m = try #require(base.graph.variables.first { $0.name == "M" })
        let inputs = try base.applying(.effect(0, m.id, 0.6))
        let analyst = CausalAnalyst()
        let analysis = try await analyst.analyze(inputs)
        let answer = try #require(analysis.frontDoor)
        #expect(answer.carriers.map(inputs.graph.name) == ["M", "N"])
        #expect(answer.others.map(inputs.graph.name) == ["W"])
        #expect(answer.regressions.map { $0.equation(in: inputs.graph) } == ["M ~ T", "N ~ T", "Y ~ T + M + N + W"])
        #expect(answer.regressions.map { $0.keep(in: inputs.graph) } == ["T = 0.6", "T = 0.3", "M = 0.3, N = 0.3"])
        #expect(abs(answer.finds - 0.27) < 1e-12)
        #expect(abs(answer.finds - (try #require(analysis.effect))) < 1e-12)
        #expect(analysis.plan(from: StudyInputs()) == nil)
        let moved = try inputs.applying(.move(m.id, x: 0.1, y: 0.25))
        let again = try await analyst.analyze(moved)
        #expect(again.frontDoor?.finds == answer.finds)
        let bypass = try moved.applying(.addArrow(0, 1))
        let changed = try await analyst.analyze(bypass)
        #expect(changed.frontDoor == nil)
    }

    @Test func variableNamesCannotLookLikeSeveralPredictors() async throws {
        let inputs = try study("T -> M -> Y").applying(.rename(3, "Practice + homework"))
        let result = try await CausalAnalyst().analyze(inputs)
        let answer = try #require(result.frontDoor)
        #expect(answer.regressions.first?.equation(in: inputs.graph) == #""Practice + homework" ~ T"#)
        #expect(answer.regressions.last?.equation(in: inputs.graph) == #"Y ~ T + "Practice + homework""#)
        #expect(answer.regressions.last?.keep(in: inputs.graph) == #""Practice + homework" = 0.3"#)
    }

    @Test func smallestSetInGraphOrder() async throws {
        let inputs = try study("T -> A -> M -> Y B -> Y")
        let analysis = try await CausalAnalyst().analyze(inputs)
        let answer = try #require(analysis.frontDoor)
        #expect(answer.carriers.map(inputs.graph.name) == ["A"])
        #expect(answer.others.isEmpty)
        #expect(abs(answer.finds - 0.027) < 1e-12)
    }

    @Test func omitUnsupportedOrUnnecessaryAnalysis() async throws {
        let analyst = CausalAnalyst()
        for arrows in [
            "T -> Y T -> M -> Y", "T -> M -> Y M [latent]", "U -> M T -> M -> Y", "C -> {T M} T -> M -> Y", "",
            "Y -> T",
        ] {
            let analysis = try await analyst.analyze(study(arrows))
            #expect(analysis.frontDoor == nil, "\(arrows)")
        }
        let inputs = try study("T -> M -> Y")
        let measured = try inputs.applying(.measure(2, true))
        let adjusted = try await analyst.analyze(measured)
        #expect(adjusted.hasAnswer && !adjusted.current.isValid && adjusted.frontDoor == nil)
        let impossible = try await analyst.analyze(inputs.applying(.effect(0, 3, 1.1)))
        #expect(impossible.impossible != nil && impossible.frontDoor == nil)
        #expect(impossible.plan(from: StudyInputs()) == nil)
        #expect(impossible.effectWarning?.contains("variation in M") == true)
        #expect(adjusted.effectWarning == nil)
    }

    @Test func tutoringRequiresRemovingTheDirectPath() async throws {
        let hidden = try CausalInputs.tutoring().applying(.measure(0, false))
        let analyst = CausalAnalyst()
        let direct = try await analyst.analyze(hidden)
        #expect(direct.frontDoor == nil)
        let indirect = try await analyst.analyze(hidden.applying(.removeArrow(3, 5)))
        let answer = try #require(indirect.frontDoor)
        #expect(answer.carriers == [4])
        #expect(answer.explanation.contains("0.08"))
        #expect(answer.assumptions(in: hidden.graph).contains("Practice"))
        #expect(indirect.plan(from: StudyInputs()) == nil)
        #expect(indirect.remedies.map(indirect.action) == ["Measure Prior grade", "Randomly assign Tutoring"])
    }
}
