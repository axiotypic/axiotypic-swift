import AxiotypicCausal
import Testing

func makeGraph(_ names: [String], _ arrows: [CausalArrow], latent: Set<String> = []) throws -> CausalGraph {
    try CausalGraph(
        variables: names.map { CausalVariable($0, isLatent: latent.contains($0)) },
        arrows: arrows)
}

struct GraphTests {
    @Test func validatesDeclarationsAndArrows() {
        #expect(throws: CausalGraphError.emptyName(at: 1)) { try makeGraph(["x", "  "], []) }
        #expect(throws: CausalGraphError.duplicateVariable(at: 1)) { try makeGraph(["x", "x"], []) }
        #expect(throws: CausalGraphError.unknownEndpoint(at: 0)) { try makeGraph(["x"], [.init("x", "y")]) }
        #expect(throws: CausalGraphError.duplicateArrow(at: 1)) {
            try makeGraph(["a", "b"], [.init("a", "b"), .init("a", "b")])
        }
        #expect(throws: CausalGraphError.cycle) { try makeGraph(["a"], [.init("a", "a")]) }
        #expect(throws: CausalGraphError.cycle) {
            try makeGraph(["a", "b", "c"], [.init("a", "b"), .init("b", "c"), .init("c", "a")])
        }
    }

    @Test func declarationOrderAndQueries() throws {
        let graph = try makeGraph(["D", "C", "B", "A"], [.init("A", "C"), .init("B", "C"), .init("A", "D")])
        #expect(graph.topologicalOrder == ["B", "A", "C", "D"])
        #expect(try graph.parents(of: "C") == ["A", "B"])
        #expect(try graph.children(of: "A") == ["C", "D"])
        #expect(throws: CausalGraphError.unknownVariable) { try graph.ancestors(of: "E") }
        #expect(throws: CausalGraphError.sameEndpoint) { try graph.totalEffect(of: "B", on: "B") }
        #expect(throws: CausalGraphError.conditionedEndpoint) { try graph.isDSeparated("A", "B", given: ["B"]) }
        #expect(throws: CausalGraphError.invalidPath) { try graph.isPathOpen(["C", "D"]) }
        #expect(throws: CausalGraphError.invalidPath) { try graph.isPathOpen(["C", "B", "C"]) }
        let question = try graph.totalEffect(of: "A", on: "D")
        #expect(throws: CausalGraphError.conditionedEndpoint) { try question.checkAdjustment(["A"]) }
        #expect(try question.checkAdjustment(["B", "C", "B"]).variables == ["C", "B"])
    }

    @Test func colliderOpensThroughADescendant() throws {
        let graph = try makeGraph(
            ["A", "B", "C", "D"], [.init("A", "C"), .init("B", "C"), .init("C", "D")])
        #expect(try graph.isDSeparated("A", "B"))
        #expect(try !graph.isPathOpen(["A", "C", "B"]))
        let path = try #require(try graph.openPath(from: "A", to: "B", given: ["D"]))
        #expect(path.colliders == ["C"])
        #expect(path.arrows == [CausalArrow("A", "C"), CausalArrow("B", "C")])
        #expect(path.openingRoutes["C"] == ["C", "D"])
        #expect(try graph.isPathOpen(path.variables, given: ["C"]))
        #expect(try graph.isDSeparated("A", "D", given: ["C"]))
    }

    @Test func equallyShortOpeningRoutesUseTheOrderOfTheInputs() throws {
        let graph = try makeGraph(
            ["A", "B", "C", "D", "E"],
            [.init("A", "C"), .init("B", "C"), .init("C", "D"), .init("C", "E")])
        let given = ["E", "D", "E"]
        let path = try #require(try graph.openPath(from: "A", to: "B", given: given))
        #expect(path.openingRoutes["C"] == ["C", "E"])
        #expect(try !graph.isDSeparated("A", "B", given: given))
        #expect(try graph.isPathOpen(path.variables, given: given))

        // Adjustment checks always use declaration order, even for their explanations.
        let check = try graph.totalEffect(of: "A", on: "B").checkAdjustment(given)
        let opened = try #require(check.diagnostics.first { $0.code == .openedCollider })
        #expect(opened.variables == ["D", "E"])
        #expect(opened.path?.openingRoutes["C"] == ["C", "D"])
    }

    @Test func colliderExplanationFollowsArrowOrder() throws {
        // The path through U is shorter, so the check searches separately for a collider.
        // Both A and B reach C, but the arrow from T to B comes first.
        let graph = try makeGraph(
            ["T", "Y", "A", "B", "C", "U"],
            [
                .init("U", "T"), .init("U", "Y"), .init("T", "B"), .init("T", "A"),
                .init("A", "C"), .init("B", "C"), .init("Y", "C"),
            ])
        let check = try graph.totalEffect(of: "T", on: "Y").checkAdjustment(["C"])
        let collider = try #require(check.diagnostics.first { $0.code == .openedCollider })
        #expect(collider.path?.variables == ["T", "B", "C", "Y"])
    }

    @Test func firstSmallestSeparatorAndLimits() throws {
        let graph = try makeGraph(
            ["A", "D", "C", "B"], [.init("A", "B"), .init("B", "C"), .init("C", "D")])
        let none = try graph.independencies(limit: 0)
        #expect(none.statements.isEmpty && !none.isComplete)
        let one = try graph.independencies(limit: 1)
        #expect(!one.isComplete)
        let first = try #require(one.statements.first)
        #expect(first.first == "A" && first.second == "D")
        #expect(first.given == ["C"])
        let all = try graph.independencies(limit: 3)
        #expect(all.isComplete && all.statements.count == 3)
        #expect(throws: CausalGraphError.negativeLimit) { try graph.independencies(limit: -1) }
        #expect(try makeGraph([], []).independencies(limit: 0).isComplete)
    }

    @Test func longChainUsesNoRecursion() throws {
        let names = (0..<10_000).map(String.init)
        let graph = try makeGraph(names, zip(names, names.dropFirst()).map(CausalArrow.init))
        #expect(try graph.canReach(from: "0", to: "9999"))
        #expect(try graph.isDSeparated("0", "9999", given: ["5000"]))
        #expect(try graph.independencies(limit: 1).statements.first?.given == ["1"])
    }

    @Test func cancellationDoesNotReturnAPartialAnswer() async throws {
        let graph = try makeGraph(["T", "Y", "A"], [.init("A", "T"), .init("A", "Y")])
        let question = try graph.totalEffect(of: "T", on: "Y")
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            #expect(throws: CancellationError.self) { try graph.independencies(limit: 0) }
            #expect(throws: CancellationError.self) { try question.minimalAdjustmentSets(limit: 1) }
            #expect(throws: CancellationError.self) { try question.hasAdjustmentSet() }
            #expect(throws: CancellationError.self) { try question.checkAdjustment([]) }
            #expect(throws: CausalGraphError.negativeLimit) { try question.minimalAdjustmentSets(limit: -1) }
        }
        task.cancel()
        await task.value
        #expect(try question.findAdjustmentSet() == ["A"])
    }
}
