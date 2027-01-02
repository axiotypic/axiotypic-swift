import Foundation
import Testing

struct GraphEditorTests {
    // A and B point to C. A also points to B. D can replace an endpoint.
    private func editor() throws -> GraphEditor {
        let text = "dag { A [e] B [adjusted] C [o] D A -> B -> C A -> C }"
        return try GraphEditor(GraphFile.read(Data(text.utf8)).inputs)
    }

    @Test func failedEditKeepsGraphSelectionAndRedo() throws {
        var page = try editor()
        page.select(.arrow(0, 2))
        let original = page.inputs
        try page.edit(.effect(0, 2, -0.8))
        page.undo()
        #expect(throws: GraphProblem.loop) { try page.edit(.reverse(0, 2)) }
        #expect(throws: GraphProblem.selfArrow) { try page.edit(.reconnect(0, 2, from: 2, to: 2)) }
        #expect(throws: GraphProblem.repeatedArrow) { try page.edit(.reconnect(0, 2, from: 0, to: 1)) }
        #expect(throws: GraphProblem.unknownVariable) { try page.edit(.reconnect(0, 2, from: 7, to: 2)) }
        #expect(throws: GraphProblem.unknownArrow) { try page.edit(.reverse(2, 0)) }
        #expect(throws: GraphProblem.effectOutOfRange) { try page.edit(.effect(0, 1, .nan)) }
        #expect(throws: GraphProblem.duplicateName) { try page.edit(.rename(3, " a ")) }
        #expect(throws: GraphFileError.self) { try page.open(Data("{".utf8)) }
        #expect(page.inputs == original && page.canRedo && !page.canUndo)
        #expect(page.selection == .arrow(0, 2))
        page.redo()
        #expect(page.inputs.graph.arrow(from: 0, to: 2)?.effect == -0.8)
    }

    @Test func dragCommitsOnceOrCancelsAndKeepsAnalysis() throws {
        var page = try editor()
        let original = page.inputs
        try page.beginDrag(.variable(0))
        try page.previewMove(x: 0.4, y: 0.6)
        #expect(page.drawing != original.graph && page.inputs == original)
        page.cancelDrag()
        try page.finishDrag()
        #expect(page.drawing == original.graph && !page.canUndo)

        try page.beginDrag(.variable(0))
        try page.previewMove(x: 0.2, y: 0.5)
        try page.previewMove(x: -0.1, y: 1.1)
        try page.finishDrag()
        #expect(page.inputs.graph.variable(0)?.x == 0 && page.inputs.graph.variable(0)?.y == 1)
        #expect(page.inputs.hasSameResults(as: original))
        #expect(page.inputs != original)
        let moved = page.inputs
        try page.beginDrag(.variable(2))
        try page.previewMove(x: 0.2, y: 0.3)
        page.undo()
        try page.finishDrag()
        #expect(page.inputs == original && !page.canUndo && page.drag == nil)
        page.redo()
        #expect(page.inputs == moved)
        try page.edit(.arrange)
        #expect(page.inputs.hasSameResults(as: original))
        try page.edit(.rename(0, " Grade "))
        #expect(!page.inputs.hasSameResults(as: original))
        #expect(page.inputs.graph.variable(0)?.name == "Grade" && page.inputs.cause == 0)
    }

    @Test func movingAfterDeletionUsesTheVariableID() throws {
        var page = try editor()
        try page.edit(.removeVariable(1))
        let original = page.inputs
        #expect(throws: GraphProblem.unknownVariable) { try page.edit(.move(1, x: 0, y: 0)) }
        try page.beginDrag(.variable(2))
        try page.previewMove(x: .nan, y: 0.3)
        try page.finishDrag()
        #expect(page.inputs.graph.variable(2)?.x == 0.5)
        #expect(page.inputs.graph.variable(2)?.y == 0.3)
        #expect(page.inputs.graph.variable(3) == original.graph.variable(3))
        #expect(page.inputs.hasSameResults(as: original))
    }

    @Test func dragArrowAndReconnectEitherEnd() throws {
        var page = try editor()
        try page.beginDrag(.newArrow(from: 2))
        try page.finishDrag()
        #expect(!page.canUndo)
        try page.beginDrag(.newArrow(from: 2))
        try page.finishDrag(on: 3)
        #expect(page.selection == .arrow(2, 3))
        #expect(page.inputs.graph.arrows.last?.effect == 0.2)
        try page.edit(.effect(2, 3, -0.7))
        try page.beginDrag(.arrowEnd(2, 3))
        let original = page.inputs
        #expect(throws: GraphProblem.loop) { try page.finishDrag(on: 0) }
        #expect(page.inputs == original && page.drag == nil)
        try page.beginDrag(.arrowStart(2, 3))
        try page.finishDrag(on: 1)
        #expect(page.inputs.graph.arrows.last == GraphArrow(from: 1, to: 3, effect: -0.7))
        try page.edit(.reverse(1, 3))
        #expect(page.selection == .arrow(3, 1))
        try page.beginDrag(.arrowEnd(3, 1))
        try page.finishDrag(on: 0)
        #expect(page.inputs.graph.arrows.last == GraphArrow(from: 3, to: 0, effect: -0.7))
        try page.edit(.removeArrow(3, 0))
        #expect(page.selection == .none)
        page.undo()
        #expect(page.selection == .arrow(3, 0))
    }

    @Test func deletionRestoresQuestionArrowsAndSelectionOnUndo() throws {
        var page = try editor()
        let before = page.inputs
        try page.beginDrag(.variable(1))
        try page.previewMove(x: 0.9, y: 0.9)
        try page.edit(.removeVariable(1))
        try page.finishDrag()
        #expect(page.selection == .none && page.inputs.adjusted.isEmpty)
        #expect(page.inputs.graph.arrows.count == 1)
        let deleted = page.inputs
        page.undo()
        #expect(page.selection == .variable(1) && page.inputs == before)
        page.redo()
        #expect(page.inputs == deleted && page.selection == .none)
        page.select(.newArrow(from: 0, to: 3))
        try page.edit(.removeVariable(0))
        #expect(page.inputs.problems == [.cause])
        #expect(page.selection == .newArrow(from: nil, to: 3))
        page.undo()
        try page.edit(.addVariable)
        #expect(page.selection == .variable(4) && !page.canRedo)
        #expect(page.inputs.outcome == 2)
    }

    @Test func changingTheQuestionAndMeasurement() throws {
        var page = try editor()
        try page.edit(.cause(2))
        #expect(page.inputs.cause == 2 && page.inputs.outcome == 0)
        try page.edit(.outcome(1))
        #expect(page.inputs.adjusted.isEmpty)
        try page.edit(.measure(1, false))
        #expect(page.inputs.problems == [.outcome])
        try page.edit(.outcome(nil))
        #expect(throws: GraphProblem.cannotAdjust) { try page.edit(.adjust(1, true)) }
        try page.edit(.adjust(0, true))
        try page.edit(.measure(0, false))
        #expect(page.inputs.adjusted.isEmpty)
        try page.edit(.people(24.5))
        try page.edit(.targetPercent(2.5))
        #expect(page.inputs.problems == [.outcome, .people, .targetPercent])
        let note = try page.open(Data("dag { A -> B }".utf8))
        #expect(note != nil && !page.canUndo && !page.canRedo)
        #expect(page.selection == .none && page.inputs.problems == [.cause, .outcome])
    }

    @Test func removingBoxesKeepsTheDrawingUntilArrange() throws {
        let graph = try GraphFile.read(Data("dag { A -> B -> C -> D -> E -> F -> G -> H -> I }".utf8)).inputs
        var editor = GraphEditor(graph)
        #expect(graph.graph.lines == 9)
        try editor.edit(.removeVariable(4))
        try editor.edit(.removeArrow(0, 1))
        #expect(editor.inputs.graph.lines == 9)
        let saved = try GraphFile.write(editor.inputs)
        #expect(String(decoding: saved, as: UTF8.self).contains("\"lines\""))
        #expect(try GraphFile.read(saved).inputs.graph.lines == 9)
        try editor.edit(.arrange)
        #expect(editor.inputs.graph.lines == 6)
        let compact = try GraphFile.write(editor.inputs)
        #expect(!String(decoding: compact, as: UTF8.self).contains("\"lines\""))
        editor.undo()
        #expect(editor.inputs.graph.lines == 9)
    }

    @Test func everyVariableFitsAndHasADistinctName() throws {
        var page = try GraphEditor(CausalInputs(graph: StudyGraph(variables: [], arrows: [])))
        for id in 0..<15 {
            try page.edit(.addVariable)
            #expect(page.selection == .variable(id))
        }
        #expect(Set(page.inputs.graph.variables.map(\.name)).count == 15)
        #expect(throws: GraphProblem.tooManyVariables) { try page.edit(.addVariable) }
        for id in 0..<15 {
            let name = String(repeating: "界", count: 38) + String(id)
            try page.edit(.rename(id, name))
            if id != 0 { try page.edit(.addArrow(0, id)) }
        }
        let original = page.inputs
        try page.edit(.arrange)
        let variables = page.inputs.graph.variables
        #expect(variables[0].y == 0)
        #expect(variables.dropFirst().allSatisfy { $0.y > 0 })
        let rows = Dictionary(grouping: variables, by: \.y)
        #expect(rows.count == 6)
        for row in rows.values {
            #expect(row.count <= 3)
            #expect(Set(row.map(\.x)).count == row.count)
        }
        #expect(page.inputs.hasSameResults(as: original))
    }
}
