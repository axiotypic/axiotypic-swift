// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicCausal
import Foundation

struct GraphFileError: Error, Equatable {
    let problem: GraphProblem
    var line: Int?
    var column: Int?
}

struct OpenedGraph {
    let inputs: CausalInputs
    let note: String?
}

enum GraphFile {
    static let largestFile = 1_000_000
    private static let format = "study-designer-causal-graph"

    private struct Study: Codable {
        let format: String
        let version: Int32
        let variables: [Variable]
        let arrows: [Arrow]
        let adjusted: [String]
        let cause: String?
        let outcome: String?
        let people: Double?
        let targetPercent: Double?
        let lines: Int32?
    }

    private struct Variable: Codable {
        let name: String
        let isMeasured: Bool
        let x: Double
        let y: Double
    }

    private struct Arrow: Codable {
        let from: String
        let to: String
        let effect: Double
    }

    static func write(_ inputs: CausalInputs) throws -> Data {
        let graph = inputs.graph
        func name(_ id: Int) throws -> String {
            guard let variable = graph.variable(id) else { throw GraphProblem.unknownVariable }
            return variable.name
        }
        let study = Study(
            format: format, version: 1,
            variables: graph.variables.map { Variable(name: $0.name, isMeasured: $0.isMeasured, x: $0.x, y: $0.y) },
            arrows: try graph.arrows.map { try Arrow(from: name($0.from), to: name($0.to), effect: $0.effect) },
            adjusted: graph.variables.filter { inputs.adjusted.contains($0.id) }.map(\.name),
            cause: try inputs.cause.map(name), outcome: try inputs.outcome.map(name),
            people: inputs.people, targetPercent: inputs.targetPercent,
            lines: graph.lines > graph.minimumLines ? Int32(graph.lines) : nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(study)
    }

    static func read(_ data: Data) throws -> OpenedGraph {
        guard data.count <= largestFile else { throw GraphFileError(problem: .tooLarge) }
        let bytes = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data[...]
        guard let text = String(data: bytes, encoding: .utf8) else { throw GraphFileError(problem: .notAGraph) }
        do {
            if text.first(where: { !$0.isWhitespace }) == "{" {
                try checkKeys(bytes)
                let study = try JSONDecoder().decode(Study.self, from: bytes)
                return try OpenedGraph(inputs: inputs(study), note: nil)
            }
            return try imported(DAGitty.read(text))
        } catch let error as DAGittyError {
            let problem: GraphProblem =
                switch error.kind {
                case .cycle: .loop
                case .selfArrow: .selfArrow
                case .repeatedArrow: .repeatedArrow
                case .unsupportedArrow: .twoHeadedArrow
                case .syntax, .limit: .dagittySyntax
                }
            throw GraphFileError(problem: problem, line: error.line, column: error.column)
        } catch let problem as GraphProblem {
            throw GraphFileError(problem: problem)
        } catch is DecodingError {
            throw GraphFileError(problem: .notAGraph)
        }
    }

    private static func inputs(_ study: Study) throws -> CausalInputs {
        guard study.format == format else { throw GraphProblem.notAGraph }
        guard study.version == 1 else { throw GraphProblem.unsupportedVersion }
        guard study.variables.count <= StudyGraph.mostVariables else { throw GraphProblem.tooManyVariables }

        // Match the original, untrimmed names exactly, including their Unicode encoding.
        var ids: [[UInt8]: Int] = [:]
        let variables = try study.variables.enumerated().map { id, variable in
            guard ids.updateValue(id, forKey: Array(variable.name.utf8)) == nil else {
                throw GraphProblem.duplicateName
            }
            return GraphVariable(
                id: id, name: variable.name, isMeasured: variable.isMeasured, x: variable.x, y: variable.y)
        }
        func id(_ name: String) throws -> Int {
            guard let value = ids[Array(name.utf8)] else { throw GraphProblem.unknownVariable }
            return value
        }
        let arrows = try study.arrows.map { try GraphArrow(from: id($0.from), to: id($0.to), effect: $0.effect) }
        return try CausalInputs(
            graph: StudyGraph(variables: variables, arrows: arrows, lines: Int(study.lines ?? 0)),
            cause: study.cause.map(id), outcome: study.outcome.map(id), adjusted: Set(study.adjusted.map(id)),
            people: study.people, targetPercent: study.targetPercent)
    }

    private static func imported(_ file: DAGitty) throws -> OpenedGraph {
        let nodes = file.variables
        guard !nodes.isEmpty else { throw GraphProblem.noVariables }
        guard nodes.count <= StudyGraph.mostVariables else { throw GraphProblem.tooManyVariables }
        let positions = nodes.compactMap(\.position)
        let placed = positions.count == nodes.count
        func fit(_ position: Double?, in values: [Double]) -> Double {
            guard placed, let position, let low = values.min(), let high = values.max(), high > low,
                (high - low).isFinite
            else { return 0.5 }
            return (position - low) / (high - low)
        }

        let xs = positions.map(\.x)
        let ys = positions.map(\.y)
        let variables = nodes.enumerated().map { id, node in
            GraphVariable(
                id: id, name: node.name, isMeasured: !node.isLatent,
                x: fit(node.position?.x, in: xs), y: fit(node.position?.y, in: ys))
        }
        // Study Designer saves arrows grouped by source, retaining the order within each group.
        let arrows = nodes.indices.flatMap { source in
            file.arrows.filter { $0.from == source }.map {
                GraphArrow(from: $0.from, to: $0.to, effect: StudyGraph.initialEffect)
            }
        }
        var note = "DAGitty files contain no effects. Each arrow starts at 0.2 until you change it."
        var causes = nodes.indices.filter { nodes[$0].isExposure }
        var outcomes = nodes.indices.filter { nodes[$0].isOutcome }
        // A sole outcome cannot also be the cause, regardless of declaration order.
        if let id = outcomes.first, outcomes.count == 1, causes.count > 1, causes.contains(id) {
            causes.removeAll { $0 == id }
            note += " The file lists \(nodes[id].name) in both roles. We use it as the outcome."
        } else if let id = causes.first, causes.count == 1, outcomes.count > 1, outcomes.contains(id) {
            outcomes.removeAll { $0 == id }
            note += " The file lists \(nodes[id].name) in both roles. We use it as the cause."
        }
        func names(_ ids: [Int]) -> String {
            ids.map { nodes[$0].name }.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        }
        if causes.count > 1 {
            note +=
                " The file lists \(names(causes)) as causes. Choose one cause. The planner cannot estimate their joint effect."
        }
        if outcomes.count > 1 {
            note += " The file lists \(names(outcomes)) as outcomes. Choose one outcome."
        }
        var inputs = try CausalInputs(
            graph: StudyGraph(variables: variables, arrows: arrows),
            cause: causes.count == 1 ? causes.first : nil, outcome: outcomes.count == 1 ? outcomes.first : nil,
            adjusted: Set(nodes.indices.filter { nodes[$0].isAdjusted }))
        if !placed { inputs = try inputs.applying(.arrange) }
        return OpenedGraph(inputs: inputs, note: note)
    }

    // JSONDecoder ignores unknown and duplicate keys and accepts trailing commas. Check these
    // before decoding, while every spelling of a key is still present in the input.
    private static func checkKeys(_ data: Data) throws {
        let root: Set<String> = [
            "format", "version", "variables", "arrows", "adjusted", "cause", "outcome", "people", "targetPercent",
            "lines",
        ]
        let children: [String: Set<String>] = [
            "variables": ["name", "isMeasured", "x", "y"], "arrows": ["from", "to", "effect"],
        ]
        let bytes = Array(data)
        var seen: [Set<String>] = []
        var field = ""
        var index = 0
        var afterComma = false
        func skipSpace() {
            while index < bytes.count && [9, 10, 13, 32].contains(bytes[index]) { index += 1 }
        }
        while index < bytes.count {
            skipSpace()
            guard index < bytes.count else { break }
            let start = index
            let token = bytes[index]
            index += 1
            switch token {
            case UInt8(ascii: "{"):
                guard seen.count < 2 else { throw GraphProblem.notAGraph }
                seen.append([])
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                guard !afterComma else { throw GraphProblem.notAGraph }
                if token == UInt8(ascii: "}"), seen.popLast() == nil { throw GraphProblem.notAGraph }
            case UInt8(ascii: "\""):
                while index < bytes.count && bytes[index] != token {
                    index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1
                }
                guard index < bytes.count else { throw GraphProblem.notAGraph }
                index += 1
                let end = index
                skipSpace()
                if index < bytes.count, bytes[index] == UInt8(ascii: ":") {
                    let key = try JSONDecoder().decode(String.self, from: Data(bytes[start..<end]))
                    let allowed = seen.count == 1 ? root : children[field] ?? []
                    guard !seen.isEmpty, allowed.contains(key), seen[seen.count - 1].insert(key).inserted else {
                        throw GraphProblem.notAGraph
                    }
                    if seen.count == 1 { field = key }
                }
            case UInt8(ascii: "."), UInt8(ascii: "E"), UInt8(ascii: "e"):
                // JSONDecoder also accepts a floating-point spelling of an integer.
                if field == "version" || field == "lines" { throw GraphProblem.notAGraph }
            default: break
            }
            afterComma = token == UInt8(ascii: ",")
        }
    }
}
