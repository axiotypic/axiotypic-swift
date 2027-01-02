import AxiotypicCausal
import Foundation
import Testing

struct DAGittyTests {
    private struct Examples: Decodable {
        let cases: [Example]
        struct Example: Decodable {
            let text: String
            let line, column: Int
            let variables, latent, treatments, outcomes, adjusted: [String]?
            let positions: [Position]?
            let arrows: [Arrow]?
        }
        struct Position: Decodable {
            let id: String
            let x, y: Double
        }
        struct Arrow: Decodable {
            let from, to: String
        }
    }

    @Test func sharedDocuments() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("test-data/axiotypic-dotnet/dagitty.json"))
        let examples = try JSONDecoder().decode(Examples.self, from: data)
        #expect(!examples.cases.isEmpty)
        for item in examples.cases {
            do {
                let file = try DAGitty.read(item.text)
                let variables = file.variables
                #expect(item.line == 0)
                #expect(variables.map(\.name).sorted() == item.variables?.sorted())
                #expect(variables.filter(\.isLatent).map(\.name).sorted() == item.latent?.sorted())
                #expect(variables.filter(\.isAdjusted).map(\.name).sorted() == item.adjusted?.sorted())
                #expect(variables.filter(\.isExposure).map(\.name).sorted() == item.treatments?.sorted())
                #expect(variables.filter(\.isOutcome).map(\.name).sorted() == item.outcomes?.sorted())
                let arrows = file.arrows.map { CausalArrow(variables[$0.from].name, variables[$0.to].name) }
                #expect(Set(arrows) == Set(try #require(item.arrows).map { CausalArrow($0.from, $0.to) }))
                #expect(variables.compactMap(\.position).count == item.positions?.count)
                for place in try #require(item.positions) {
                    let actual = try #require(variables.first { $0.name == place.id }?.position)
                    #expect(actual.x == place.x && actual.y == place.y)
                }
            } catch let error as DAGittyError {
                #expect(error.line == item.line && error.column == item.column, "\(item.text)")
            }
        }
    }

    @Test func preservesOrderAndLimitsInput() throws {
        let file = try DAGitty.read("dag { {B A B} -> C C [pos=\"1,2\"] }")
        #expect(file.variables.map(\.name) == ["B", "A", "C"])
        #expect(file.arrows.map(\.from) == [0, 1])
        let nested = "dag {" + String(repeating: "{", count: 65) + "A" + String(repeating: "}", count: 66)
        for text in [nested, String(repeating: " ", count: 1_000_001), "dag { A [pos=\"1e2,3\"] }", "dag { node }"] {
            #expect(throws: DAGittyError.self) { try DAGitty.read(text) }
        }
    }

    @Test func graphAndReaderAgreeOnWhitespace() throws {
        // A combining accent after a space is a separate non-whitespace scalar.
        let name = " \u{301}"
        let file = try DAGitty.read("dag { \"\(name)\" }")
        let graph = try makeGraph(file.variables.map(\.name), [])
        #expect(graph.topologicalOrder == [name])
    }

    @Test func canonicallyEquivalentNamesRemainDistinctInAFile() throws {
        let file = try DAGitty.read("dag { \"é\" -> \"e\u{301}\" }")
        #expect(file.variables.count == 2)
        #expect(file.arrows.first?.from == 0 && file.arrows.first?.to == 1)
        #expect(throws: CausalGraphError.duplicateVariable(at: 1)) { try makeGraph(file.variables.map(\.name), []) }
    }

    @Test func reportsTheSourceOfTheProblem() throws {
        // The first name occupies two UTF-16 code units. A CRLF starts one new line.
        let text = "dag {\r\n \"🎓\" <-> Y }"
        do {
            _ = try DAGitty.read(text)
            Issue.record("Accepted a two-headed arrow")
        } catch let error as DAGittyError {
            #expect(error.kind == .unsupportedArrow)
            #expect(error.line == 2 && error.column == 7)
        }
    }

    @Test func locatesTheSameCycleAsDotNet() throws {
        // R leads to the second cycle. It has no parents, so .NET removes it before tracing the first cycle.
        let text = "dag {\n R\n A -> B\n B -> A\n R -> X\n X -> Y\n Y -> X\n}"
        do {
            _ = try DAGitty.read(text)
            Issue.record("Accepted a graph with two cycles")
        } catch let error as DAGittyError {
            #expect(error.kind == .cycle)
            #expect(error.line == 4 && error.column == 4)
        }
    }

    @Test func limitsApplyToExpandedArrowsAndDistinctVariables() throws {
        let names = (0..<10_000).map(String.init)
        let chain = "dag { " + names.joined(separator: " -> ") + " }"
        #expect(try DAGitty.read(chain).variables.count == 10_000)
        let tooMany = "dag { " + names.joined(separator: " ") + " extra }"
        let left = names.prefix(320).joined(separator: " ")
        let right = names.suffix(320).joined(separator: " ")
        for text in [tooMany, "dag { {\(left)} -> {\(right)} }"] {
            do {
                _ = try DAGitty.read(text)
                Issue.record("Accepted input over the limit")
            } catch let error as DAGittyError {
                #expect(error.kind == .limit)
            }
        }
    }
}
