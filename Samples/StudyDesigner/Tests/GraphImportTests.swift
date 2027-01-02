import Foundation
import Testing

struct GraphImportTests {
    private func open(_ text: String) throws -> OpenedGraph {
        try GraphFile.read(Data("dag { \(text) }".utf8))
    }

    @Test func chooseAmongSeveralCauses() async throws {
        let file = try open("X [e] W [e,adjusted] Y [o] W -> X -> Y W -> Y")
        let inputs = file.inputs
        #expect(inputs.problems == [.cause])
        #expect(file.note?.contains("X and W") == true)
        #expect(file.note?.contains("joint effect") == true)
        #expect(inputs.outcome == 2 && inputs.adjusted == [1])
        let analyst = CausalAnalyst()
        await #expect(throws: AnalysisError.incompleteInputs) { try await analyst.analyze(inputs) }
        let saved = try GraphFile.write(inputs)
        #expect(try GraphFile.read(saved).inputs == inputs)
        let x = try inputs.applying(.cause(0))
        #expect(x.adjusted == [1] && x.problems.isEmpty)
        #expect(try await analyst.analyze(x).plan(from: StudyInputs()) != nil)
        let w = try inputs.applying(.cause(1))
        #expect(w.adjusted.isEmpty && w.problems.isEmpty)
    }

    @Test func chooseAmongSeveralOutcomes() throws {
        let file = try open("T [exposure] Y [outcome] Z [outcome] T -> Y T -> Z")
        #expect(file.inputs.problems == [.outcome])
        #expect(file.inputs.cause == 0 && file.inputs.outcome == nil)
        #expect(file.note?.contains("Y and Z") == true)
        let both = try open("X [e] W [e] Y [o] Z [o] X -> Y W -> Z")
        #expect(both.inputs.problems == [.cause, .outcome])
        #expect(both.note?.contains("X and W") == true && both.note?.contains("Y and Z") == true)
    }

    @Test func choicesKeepTheKnownRoleAndAllowACompleteQuestionToReverse() throws {
        let inputs = try open("X [e] W [e] Y [o] Z [latent]").inputs
        #expect(inputs.causeChoices.map(\.id) == [0, 1])
        #expect(inputs.outcomeChoices.map(\.id) == [0, 1, 2])
        let chosen = try inputs.applying(.cause(0))
        #expect(chosen.causeChoices.map(\.id) == [0, 1, 2])
        let reversed = try chosen.applying(.cause(2))
        #expect(reversed.cause == 2 && reversed.outcome == 0)
        let hidden = try reversed.applying(.measure(2, false))
        #expect(hidden.causeChoices.map(\.id) == [0, 1, 2])
        #expect(hidden.outcomeChoices.map(\.id) == [0, 1])
        #expect(try chosen.applying(.outcome(nil)).outcomeChoices.map(\.id) == [1, 2])
    }

    @Test func reserveTheOnlyCandidateForItsRole() throws {
        let first = try open("X [e,o] W [e] W -> X")
        #expect(first.inputs.cause == 1 && first.inputs.outcome == 0)
        #expect(first.note?.contains("as the outcome") == true)
        let second = try open("Y [o] X [e,o] X -> Y")
        #expect(second.inputs.cause == 1 && second.inputs.outcome == 0)
        #expect(second.note?.contains("as the cause") == true)
        let third = try open("X [e,o] W [e] V [e] W -> X V -> X")
        #expect(third.inputs.problems == [.cause] && third.inputs.outcome == 0)
        #expect(third.note?.contains("W and V") == true)
        #expect(try open("X [e,o] W [e,o] X -> W").inputs.problems == [.cause, .outcome])
        #expect(throws: GraphFileError(problem: .causeIsOutcome)) { try open("X [e,o]") }
    }
}
