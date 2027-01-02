#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import Testing

struct GraphPageTests {
    @Test func tutoringHasRoomForTheDirectAndIndirectPaths() throws {
        let inputs = try CausalInputs.tutoring()
        let graph = inputs.graph
        let tutoring = try #require(graph.variable(3))
        let score = try #require(graph.variable(5))
        let practice = try #require(graph.variable(4))
        #expect(tutoring.y == score.y)
        #expect(practice.y > score.y)
        #expect(tutoring.x < practice.x && practice.x < score.x)
    }

    @Test func selectedPathAndCorrection() async throws {
        let analyst = CausalAnalyst()
        let study = try CausalInputs.tutoring().applying(.adjust(0, false)).applying(.adjust(1, false))
        let invalid = try await analyst.analyze(study)
        let problem = try #require(invalid.highlightedFault)
        #expect(invalid.explanation(problem).contains("Prior grade"))
        #expect(invalid.correction(problem) == "Adjust for Prior grade")
        #expect(problem.arrows.count == 2)
        #expect(problem.arrows.allSatisfy { $0.from == 0 })
        #expect(invalid.effectArrows.count == 3)
        #expect(invalid.current.sizeLabel == "Does not estimate the total effect")
        let corrected = try await analyst.analyze(study.applying(.adjust(#require(problem.fix), true)))
        #expect(corrected.highlightedFault == nil)
        #expect(corrected.current.sizeLabel == "178 people")
        let blocked = try await analyst.analyze(corrected.inputs.applying(.adjust(4, true)))
        let practice = try #require(blocked.highlightedFault)
        #expect(blocked.correction(practice) == "Stop adjusting for Practice")
        #expect(practice.arrows.allSatisfy(blocked.effectArrows.contains))
    }

    @Test func remediesAreSingleEditsAndRejectStaleResults() async throws {
        let analyst = CausalAnalyst()
        let study = try CausalInputs.tutoring().applying(.measure(0, false))
        let analysis = try await analyst.analyze(study)
        #expect(analysis.remedies.map(analysis.action) == ["Measure Prior grade", "Randomly assign Tutoring"])
        for remedy in analysis.remedies {
            var editor = GraphEditor(study)
            editor.apply(remedy.inputs, to: analysis.inputs)
            let changed = try await analyst.analyze(editor.inputs)
            #expect(changed.current == remedy.choice)
            #expect(changed.plan(from: StudyInputs()) != nil)
            editor.undo()
            #expect(editor.inputs == study)
            editor.redo()
            #expect(editor.inputs == remedy.inputs)
            editor.undo()
            try editor.edit(.people(nil))
            editor.apply(remedy.inputs, to: analysis.inputs)
            #expect(editor.inputs.problems == [.people])
        }
    }

    @Test func smallArrowEffectsFitTheDrawing() {
        let arrow = GraphArrow(from: 0, to: 1, effect: -0.000000001234)
        let label = arrow.effectLabel
        #expect(label.count <= 7)
        #expect(Double(label) == -1.2e-9)
        #expect(GraphArrow(from: 0, to: 1, effect: 0.12).effectLabel == "0.12")
    }

    @Test func drawingKeepsAllArrowsAndLabels() throws {
        for width in [340.0, 540.0, 760.0] {
            let graph = try CausalInputs.tutoring().graph
            let drawing = GraphDrawing(graph: graph, width: width)
            #expect(!drawing.rearranged)
            #expect(drawing.links.count == graph.arrows.count)
            let bounds = CGRect(x: 0, y: 0, width: width, height: GraphDrawing.height(graph))
            for link in drawing.links {
                #expect(bounds.contains(link.label))
                #expect(!drawing.boxes.values.contains { $0.intersects(link.label) })
                #expect(!link.label.contains(link.end))
                #expect(link.start != link.end)
            }
        }
    }

    @Test func labelsAvoidAThirdBoxAtBothEdges() throws {
        let study = try GraphFile.read(Data("dag { X [e] Y [o] Z X -> Y }".utf8)).inputs
        for edge in [0.0, 1.0] {
            let graph = try study.applying(.move(0, x: 0, y: edge))
                .applying(.move(1, x: 0.5, y: edge))
                .applying(.move(2, x: 0.25, y: edge == 0 ? 0.18 : 0.82)).graph
            let drawing = GraphDrawing(graph: graph, width: 340)
            let link = try #require(drawing.links.first)
            #expect(!drawing.rearranged)
            #expect(link.label.width > 0 && link.label.minY >= 0 && link.label.maxY <= GraphDrawing.height(graph))
            #expect(!drawing.boxes.values.contains { $0.intersects(link.label) })
        }
    }

    @Test func crossingArrowsKeepBothHeadsVisible() throws {
        let study = try GraphFile.read(Data("dag { A B C D A -> B C -> D }".utf8)).inputs
        let graph = try study.applying(.move(0, x: 0.5, y: 0))
            .applying(.move(1, x: 0.5, y: 1))
            .applying(.move(2, x: 0, y: 0.5))
            .applying(.move(3, x: 189.0 / 228, y: 0.5)).graph
        let drawing = GraphDrawing(graph: graph, width: 340)
        for link in drawing.links {
            for other in drawing.links {
                #expect(!link.label.insetBy(dx: -10, dy: -10).contains(other.end))
            }
        }
    }

    @Test func invalidChoiceRemainsVisibleWhenEffectsAreImpossible() async throws {
        let inputs = try CausalInputs.tutoring().applying(.adjust(0, false)).applying(.effect(3, 5, 1.5))
        let analysis = try await CausalAnalyst().analyze(inputs)
        #expect(analysis.impossible != nil)
        let valid = try #require(analysis.best)
        #expect(!analysis.current.isValid)
        #expect(analysis.current.sizeLabel == "Invalid adjustment. Check the effects.")
        #expect(valid.sizeLabel == "Valid adjustment. Check the effects.")
    }

    @Test func overlappingPositionsAndShortArrows() throws {
        let study = try GraphFile.read(Data("dag { X [e] Y [o] X -> Y }".utf8)).inputs
        let pair = try study.applying(.move(0, x: 0, y: 0)).applying(.move(1, x: 0.5, y: 0))
        let drawing = GraphDrawing(graph: pair.graph, width: 340)
        let link = try #require(drawing.links.first)
        #expect(!drawing.rearranged)
        #expect(link.label.minY > 54)
        #expect(!link.label.contains(link.end))
        let crowded = try pair.applying(.move(1, x: 0, y: 0))
        let arranged = GraphDrawing(graph: crowded.graph, width: 340)
        #expect(arranged.rearranged)
        #expect(arranged.links.count == 1)
        #expect(arranged.boxes[0] != arranged.boxes[1])
    }
}
