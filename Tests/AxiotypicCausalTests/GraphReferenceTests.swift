import AxiotypicCausal
import Foundation
import Testing

private struct References: Decodable {
    let graphs: [Example]

    struct Example: Decodable {
        let name: String
        let variables: [Variable]
        let arrows: [Arrow]
        let relatives: [Relatives]
        let separation: [Separation]?
        let minimalSeparators: [Separators]
        let adjustment: [Adjustment]
        let control: Control?

        var names: [String] { variables.map(\.name) }
        var measured: [String] { variables.filter { !$0.latent }.map(\.name) }

        func graph() throws -> CausalGraph {
            try CausalGraph(
                variables: variables.map { CausalVariable($0.name, isLatent: $0.latent) },
                arrows: arrows.map { CausalArrow($0.from, $0.to) })
        }
    }

    struct Variable: Decodable {
        let name: String
        let latent: Bool
    }

    struct Arrow: Decodable {
        let from, to: String
    }

    struct Relatives: Decodable {
        let variable: String
        let parents, children, ancestors, descendants: [String]
    }

    struct Separation: Decodable {
        let first, second: String
        let separatedBy: [[String]]
    }

    struct Separators: Decodable {
        let first, second: String
        let sets: [[String]]
    }

    struct Adjustment: Decodable {
        let treatment, outcome: String
        let valid, minimal: [[String]]
    }

    struct Control: Decodable {
        let treatment, outcome, variable, verdict: String
    }
}

struct GraphReferenceTests {
    @Test func sharedGraphs() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("test-data/axiotypic-dotnet/graphs.json")
        let examples = try JSONDecoder().decode(References.self, from: Data(contentsOf: file)).graphs
        #expect(!examples.isEmpty)
        for example in examples {
            let graph = try example.graph()
            try checkRelatives(graph, example)
            try checkSeparation(graph, example)
            try checkIndependencies(graph, example)
            try checkAdjustments(graph, example)
        }
    }

    private func checkRelatives(_ graph: CausalGraph, _ example: References.Example) throws {
        #expect(Set(graph.topologicalOrder) == Set(example.names))
        var earlier: Set<String> = []
        for name in graph.topologicalOrder {
            let expected = try #require(example.relatives.first { $0.variable == name })
            #expect(try Set(graph.parents(of: name)) == Set(expected.parents))
            #expect(try Set(graph.children(of: name)) == Set(expected.children))
            #expect(try Set(graph.ancestors(of: name)) == Set(expected.ancestors))
            #expect(try Set(graph.descendants(of: name)) == Set(expected.descendants))
            #expect(earlier.isSuperset(of: expected.ancestors))
            earlier.insert(name)
            for other in example.names where other != name {
                #expect(try graph.canReach(from: name, to: other) == expected.descendants.contains(other))
            }
        }
    }

    // Only the small reference graphs enumerate every subset. The library searches paths and cuts.
    private func subsets(_ names: [String], excluding first: String, _ second: String) -> [[String]] {
        var sets: [[String]] = [[]]
        for name in names where name != first && name != second {
            sets += sets.map { $0 + [name] }
        }
        return sets
    }

    private func checkSeparation(_ graph: CausalGraph, _ example: References.Example) throws {
        for pair in example.separation ?? [] {
            let expected = Set(pair.separatedBy.map { Set($0) })
            for inputs in subsets(example.names, excluding: pair.first, pair.second) {
                let path = try graph.openPath(from: pair.first, to: pair.second, given: inputs)
                #expect((path == nil) == expected.contains(Set(inputs)), "\(example.name) \(pair) \(inputs)")
                #expect(try graph.isDSeparated(pair.first, pair.second, given: inputs) == (path == nil))
                if let path {
                    #expect(try graph.isPathOpen(path.variables, given: inputs))
                    #expect(path.variables.first == pair.first && path.variables.last == pair.second)
                    #expect(path.arrows.allSatisfy(graph.arrows.contains))
                }
            }
        }
    }

    private func checkIndependencies(_ graph: CausalGraph, _ example: References.Example) throws {
        let report = try graph.independencies(limit: .max)
        #expect(report.isComplete)
        var position = 0
        for pair in example.minimalSeparators {
            let separating = try subsets(example.measured, excluding: pair.first, pair.second)
                .filter { try graph.isDSeparated(pair.first, pair.second, given: $0) }.map { Set($0) }
            let minimal = separating.filter { candidate in !separating.contains { $0.isStrictSubset(of: candidate) } }
            #expect(Set(minimal) == Set(pair.sets.map { Set($0) }), "\(example.name) \(pair)")
            guard !pair.sets.isEmpty else { continue }

            let options = pair.sets.map { set in example.names.indices.filter { set.contains(example.names[$0]) } }
            let best = try #require(
                options.min {
                    $0.count == $1.count ? $0.lexicographicallyPrecedes($1) : $0.count < $1.count
                })
            try #require(position < report.statements.count)
            let statement = report.statements[position]
            #expect(statement.first == pair.first && statement.second == pair.second, "\(example.name) \(pair)")
            #expect(statement.given == best.map { example.names[$0] }, "\(example.name) \(pair)")
            position += 1
        }
        #expect(position == report.statements.count, "\(example.name)")
    }

    private func checkAdjustments(_ graph: CausalGraph, _ example: References.Example) throws {
        for adjustment in example.adjustment {
            let t = adjustment.treatment
            let y = adjustment.outcome
            let question = try graph.totalEffect(of: t, on: y)
            let expected = Set(adjustment.valid.map { Set($0) })
            for inputs in subsets(example.measured, excluding: t, y) {
                let result = try question.checkAdjustment(inputs)
                #expect(result.isValid == expected.contains(Set(inputs)), "\(example.name) \(t) to \(y), \(inputs)")
                for diagnostic in result.diagnostics where diagnostic.code == .openedCollider {
                    let path = try #require(diagnostic.path)
                    #expect(try graph.isPathOpen(path.variables, given: inputs))
                    #expect(!path.colliders.isEmpty)
                }
            }
            let minimal = try question.minimalAdjustmentSets(limit: adjustment.minimal.count)
            #expect(minimal.isComplete)
            #expect(minimal.hasAdjustmentSet == !expected.isEmpty)
            #expect(try question.hasAdjustmentSet() == !expected.isEmpty)
            #expect(try question.findAdjustmentSet() == minimal.sets.first)
            #expect(minimal.sets.count == adjustment.minimal.count)
            #expect(
                Set(minimal.sets.map { Set($0) }) == Set(adjustment.minimal.map { Set($0) }),
                "\(example.name) \(t) to \(y)")
            if let optimal = try question.optimalAdjustmentSet() {
                #expect(expected.contains(Set(optimal)))
            }
        }
        if let control = example.control {
            let question = try graph.totalEffect(of: control.treatment, on: control.outcome)
            // Neither choice works for the undecidable example. Model 10 is already biased before adjustment.
            let unadjusted = ["neutral", "bad"].contains(control.verdict) && example.name != "controlsModel10"
            let adjusted = ["neutral", "good"].contains(control.verdict)
            #expect(try question.checkAdjustment([]).isValid == unadjusted, "\(example.name)")
            #expect(try question.checkAdjustment([control.variable]).isValid == adjusted, "\(example.name)")
        }
    }
}
