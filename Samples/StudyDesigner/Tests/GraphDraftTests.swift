import Foundation
import Testing

struct GraphDraftTests {
    @Test func roundTripUnfinishedStudies() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Graph.json")
        var editor = try GraphEditor(
            CausalInputs(graph: StudyGraph(variables: [], arrows: []), people: nil, targetPercent: nil))
        for count in 0...2 {
            let data = try GraphFile.write(editor.inputs)
            try data.write(to: file, options: .atomic)
            var draft = GraphDraft()
            draft.load(try GraphFile.read(Data(contentsOf: file)))
            #expect(draft.editor?.inputs == editor.inputs)
            #expect(draft.editor?.inputs.graph.variables.count == count)
            #expect(draft.editor?.inputs.problems == [.cause, .outcome, .people, .targetPercent])
            #expect(draft.people.isEmpty && draft.target.isEmpty && !draft.hasChanges)
            if count == 0 { try editor.edit(.addNamedVariable("Tutoring")) }
            if count == 1 { try editor.edit(.addNamedVariable("Score")) }
        }
    }

    @Test func connectingAndChangingAnEffectIsOneEdit() throws {
        var editor = try GraphEditor(CausalInputs(graph: StudyGraph(variables: [], arrows: [])))
        for name in ["A", "B", "C"] { try editor.edit(.addNamedVariable(name)) }
        #expect(editor.selection == .variable(2))
        try editor.edit(.addArrow(0, 1))
        try editor.edit(.addArrow(1, 2))
        let original = editor.inputs
        let value = -0.12345678901234566
        try editor.edit(.reconnect(1, 2, from: 2, to: 0, effect: value))
        #expect(editor.selection == .arrow(2, 0))
        #expect(editor.inputs.graph.arrow(from: 2, to: 0)?.effect == value)
        editor.undo()
        #expect(editor.inputs == original && editor.selection == .arrow(1, 2))
        #expect(throws: GraphProblem.duplicateName) { try editor.edit(.addNamedVariable(" a ")) }
        #expect(throws: GraphProblem.effectOutOfRange) { try editor.edit(.reconnect(1, 2, from: 2, to: 0, effect: 3)) }
        #expect(throws: GraphProblem.loop) { try editor.edit(.addArrow(2, 0)) }
        #expect(editor.inputs == original && editor.canRedo)
        editor.redo()
        #expect(try GraphFile.read(GraphFile.write(editor.inputs)).inputs == editor.inputs)
        #expect(GraphDraft.number(GraphDraft.string(value)) == value)
    }

    @Test func saveTracksOnlyTheExportedRevision() throws {
        var draft = GraphDraft()
        draft.load(try GraphFile.read(Data("dag { A [e] B [o] A -> B }".utf8)))
        #expect(draft.note != nil && !draft.hasChanges)
        try draft.editor?.edit(.rename(0, "Source"))
        let snapshot = try #require(draft.editor?.inputs)
        try draft.editor?.edit(.removeVariable(1))
        draft.markSaved(snapshot)
        #expect(draft.hasChanges && draft.editor?.inputs.outcome == nil)
        draft.undo()
        #expect(!draft.hasChanges && draft.editor?.inputs == snapshot)
        draft.target = "1e"
        #expect(draft.hasInvalidText && draft.hasChanges)
        draft.load(OpenedGraph(inputs: snapshot, note: nil))
        #expect(!draft.hasInvalidText)
        #expect(GraphDraft.number("inf") == nil && GraphDraft.number("nan") == nil)
    }

    @Test func graphHistoryPreservesUnfinishedText() throws {
        var draft = GraphDraft()
        let blank = try CausalInputs(graph: StudyGraph(variables: [], arrows: []), people: nil, targetPercent: nil)
        draft.load(OpenedGraph(inputs: blank, note: nil))
        draft.target = "1e"
        try draft.editor?.edit(.targetPercent(GraphDraft.number(draft.target)))
        try draft.editor?.edit(.addNamedVariable("Tutor"))
        draft.undo()
        #expect(draft.target == "1e" && draft.hasInvalidText && draft.hasChanges)
        draft.redo()
        #expect(draft.target == "1e" && draft.hasInvalidText)
        draft.people = "150"
        try draft.editor?.edit(.people(150))
        draft.undo()
        #expect(draft.people.isEmpty && draft.target == "1e")
        draft.redo()
        #expect(draft.people == "150" && draft.target == "1e")
        draft.load(OpenedGraph(inputs: blank, note: nil))
        #expect(draft.target.isEmpty && !draft.hasChanges)
    }

    @Test func buildingAStudyEnablesAnalysisOnlyWhenReady() async throws {
        var editor = try GraphEditor(CausalInputs(graph: StudyGraph(variables: [], arrows: [])))
        let analyst = CausalAnalyst()
        try editor.edit(.addNamedVariable("Tutoring"))
        try editor.edit(.addNamedVariable("Score"))
        try editor.edit(.addArrow(0, 1, effect: 0.2))
        try editor.edit(.cause(0))
        let incomplete = editor.inputs
        await #expect(throws: AnalysisError.incompleteInputs) { try await analyst.analyze(incomplete) }
        try editor.edit(.outcome(1))
        let analysis = try await analyst.analyze(editor.inputs)
        #expect(analysis.plan(from: StudyInputs())?.gain == "2.0")
        try editor.edit(.effect(0, 1, -0.35))
        let changed = try await analyst.analyze(editor.inputs)
        let plan = try #require(changed.plan(from: StudyInputs()))
        #expect(plan.gain == "3.5" && plan.regression?.lowersOutcome == true)
        try editor.edit(.removeArrow(0, 1))
        let removed = try await analyst.analyze(editor.inputs)
        #expect(removed.plan(from: StudyInputs()) == nil)
    }
}
