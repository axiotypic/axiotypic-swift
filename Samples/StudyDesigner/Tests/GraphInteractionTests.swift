#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import Testing

struct GraphInteractionTests {
    private func pair() throws -> CausalInputs {
        try GraphFile.read(Data("dag { X [e] Y [o] X -> Y }".utf8)).inputs
            .applying(.move(0, x: 0, y: 0)).applying(.move(1, x: 0.5, y: 0))
    }

    @Test func selectAndReconnectShortArrow() throws {
        let drawing = GraphDrawing(graph: try pair().graph, width: 340)
        let arrow = GraphSelection.arrow(0, 1)
        let link = try #require(drawing.links.first)
        let middle = CGPoint(x: (link.start.x + link.end.x) / 2, y: link.start.y)
        #expect(drawing.selection(at: middle) == arrow)
        #expect(drawing.selection(at: CGPoint(x: link.label.midX, y: link.label.midY)) == arrow)
        #expect(drawing.handles(arrow) == [link.start, link.end])
        #expect(drawing.grip(at: middle, selection: arrow) == .arrowEnd(0, 1))
        #expect(drawing.grip(at: CGPoint(x: middle.x - 1, y: middle.y), selection: arrow) == .arrowStart(0, 1))
        #expect(drawing.grip(at: middle, selection: .none) == nil)
        #expect(drawing.grip(at: link.end, selection: .none) == .newArrow(from: 1))
        #expect(drawing.grip(at: CGPoint(x: 45, y: 35), selection: .none) == .variable(0))
        #expect(drawing.selection(at: CGPoint(x: 320, y: 310)) == .none)
    }

    @Test func previewFromVisiblePositionCommitsOnlyOnce() throws {
        let study = try pair().applying(.move(1, x: 0, y: 0))
        let drawing = GraphDrawing(graph: study.graph, width: 400)
        #expect(drawing.rearranged)
        var editor = GraphEditor(study)
        try editor.beginDrag(.variable(0))
        let delta = CGSize(width: drawing.travel.width / 4, height: 0)
        #expect(try drawing.preview(&editor, by: delta))
        #expect(editor.drawing.variable(0)?.x == 0.75)
        #expect(editor.inputs == study && !editor.canUndo)
        editor.cancelDrag()
        try editor.finishDrag()
        #expect(editor.inputs == study && !editor.canUndo)
        try editor.beginDrag(.variable(0))
        #expect(try drawing.preview(&editor, by: delta))
        try editor.finishDrag()
        #expect(editor.inputs.graph.variable(0)?.x == 0.75)
        #expect(editor.inputs.graph.variable(1)?.y == 1)
        #expect(editor.inputs.hasSameResults(as: study))
        editor.undo()
        #expect(editor.inputs == study && !editor.canUndo)
    }

    @Test func returningToStartDoesNotSaveAnAutomaticArrangement() throws {
        let study = try pair().applying(.move(1, x: 0, y: 0))
        let drawing = GraphDrawing(graph: study.graph, width: 400)
        var editor = GraphEditor(study)
        try editor.beginDrag(.variable(0))
        #expect(try drawing.preview(&editor, by: CGSize(width: 42, height: 0)))
        #expect(try drawing.preview(&editor, by: .zero))
        try editor.finishDrag()
        #expect(editor.inputs == study && !editor.canUndo)
        try drawing.nudge(&editor, id: 0, right: 0, down: -1)
        #expect(editor.inputs == study && !editor.canUndo)
    }

    @Test func keyboardMovesClampAndDeletionUsesTheSelectedPart() throws {
        var editor = GraphEditor(try pair())
        let drawing = GraphDrawing(graph: editor.inputs.graph, width: 340)
        try drawing.nudge(&editor, id: 0, right: -1, down: 0)
        #expect(!editor.canUndo)
        try drawing.nudge(&editor, id: 0, right: 0, down: 1)
        #expect(editor.inputs.graph.variable(0)?.y == 0.02)
        #expect(editor.drag == nil && editor.selection == .variable(0))
        try editor.edit(#require(editor.selection.removal))
        #expect(editor.inputs.cause == nil && editor.inputs.graph.arrows.isEmpty)
        editor.undo()
        editor.select(.arrow(0, 1))
        try editor.edit(#require(editor.selection.removal))
        #expect(editor.inputs.cause == 0 && editor.inputs.graph.arrows.isEmpty)
    }

    @Test func collisionDoesNotRearrangeOtherBoxes() throws {
        var editor = GraphEditor(try pair())
        let drawing = GraphDrawing(graph: editor.inputs.graph, width: 340)
        try editor.beginDrag(.variable(0))
        #expect(try !drawing.preview(&editor, by: CGSize(width: 48, height: 0)))
        #expect(editor.drawing == editor.inputs.graph && !editor.canUndo)
        editor.cancelDrag()
        #expect(try !drawing.preview(&editor, by: CGSize(width: 0, height: 40)))
    }
}
