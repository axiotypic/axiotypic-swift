// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicCausal
import Foundation

enum GraphProblem: String, Error {
    case notAGraph, unsupportedVersion, tooLarge, tooManyVariables, noVariables
    case duplicateName, emptyName, longName, controlCharacter, unknownVariable
    case effectOutOfRange, repeatedArrow, selfArrow, loop, causeIsOutcome, cannotAdjust
    case dagittySyntax, twoHeadedArrow, unknownArrow
}

struct GraphVariable: Equatable, Identifiable, Sendable {
    let id: Int
    var name: String
    var isMeasured: Bool = true
    var x: Double
    var y: Double

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.name.utf8.elementsEqual(rhs.name.utf8)
            && lhs.isMeasured == rhs.isMeasured && lhs.x == rhs.x && lhs.y == rhs.y
    }

    mutating func move(x: Double, y: Double) {
        self.x = x.isNaN ? 0.5 : min(1, max(0, x))
        self.y = y.isNaN ? 0.5 : min(1, max(0, y))
    }
}

struct GraphArrow: Equatable, Sendable {
    let from: Int
    let to: Int
    var effect: Double
}

// Stable integer identifiers keep the question and arrows independent of names and array indices.
struct StudyGraph: Equatable, Sendable {
    static let mostVariables = 15
    static let initialEffect = 0.2
    static let largestEffect = 2.0
    private(set) var variables: [GraphVariable]
    let arrows: [GraphArrow]

    // Removing a variable or arrow must not shrink the drawing until the next Arrange.
    private(set) var lines = 0
    private(set) var minimumLines = 0
    private var rows: [[Int]] = []

    init(variables: [GraphVariable], arrows: [GraphArrow], lines: Int = 0) throws {
        guard variables.count <= Self.mostVariables else { throw GraphProblem.tooManyVariables }
        var variables = variables
        var identifiers: Set<Int> = []
        var names: Set<[UInt32]> = []
        for i in variables.indices {
            var variable = variables[i]
            guard identifiers.insert(variable.id).inserted else { throw GraphProblem.duplicateName }
            // .NET trims Unicode whitespace. Foundation's whitespace set also removes U+200B.
            let scalars = variable.name.unicodeScalars
            guard let first = scalars.firstIndex(where: { !$0.properties.isWhitespace }),
                let last = scalars.lastIndex(where: { !$0.properties.isWhitespace })
            else { throw GraphProblem.emptyName }
            let name = String(scalars[first...last])
            guard name.utf16.count <= 40 else { throw GraphProblem.longName }
            guard
                !name.unicodeScalars.contains(where: {
                    [.control, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory)
                })
            else {
                throw GraphProblem.controlCharacter
            }
            guard names.insert(Self.nameKey(name)).inserted else { throw GraphProblem.duplicateName }
            variable.name = name
            variable.move(x: variable.x, y: variable.y)
            variables[i] = variable
        }
        for arrow in arrows {
            guard arrow.from != arrow.to else { throw GraphProblem.selfArrow }
            guard abs(arrow.effect) <= Self.largestEffect else { throw GraphProblem.effectOutOfRange }
        }
        self.variables = variables
        self.arrows = arrows
        do {
            let graph = try dag()
            var levels: [String: Int] = [:]
            for name in graph.topologicalOrder {
                let parents = try graph.parents(of: name)
                levels[name] = (parents.compactMap { levels[$0] }.max() ?? 0) + 1
            }
            let depth = levels.values.max() ?? 0
            // As in .NET, reserve room for rows of up to three variables, and for moving boxes.
            minimumLines = max((variables.count + 2 * depth) / 3, 5 + min(3, max(0, variables.count - 7)))
            self.lines = max(minimumLines, min(lines, Self.mostVariables))
            for level in 1..<(depth + 1) {
                let indices = variables.indices.filter { levels[String(variables[$0].id)] == level }
                for start in stride(from: 0, to: indices.count, by: 3) {
                    rows.append(Array(indices[start..<min(start + 3, indices.count)]))
                }
            }
        } catch CausalGraphError.cycle {
            throw GraphProblem.loop
        } catch CausalGraphError.duplicateArrow {
            throw GraphProblem.repeatedArrow
        } catch CausalGraphError.unknownEndpoint {
            throw GraphProblem.unknownVariable
        }
    }

    // Like OrdinalIgnoreCase, compare one scalar at a time. Do not compose accents or expand
    // one character into several. Names in file references are matched exactly before trimming.
    private static func nameKey(_ name: String) -> [UInt32] {
        name.unicodeScalars.map { scalar in
            let upper = scalar.properties.uppercaseMapping.unicodeScalars
            // For Greek vowels with an iota subscript, the full uppercase spelling expands,
            // but the titlecase form gives the single capital used by OrdinalIgnoreCase.
            let mapping = upper.count == 1 ? upper : scalar.properties.titlecaseMapping.unicodeScalars
            guard mapping.count == 1, let mapped = mapping.first, scalar.isASCII || !mapped.isASCII else {
                return scalar.value
            }
            return mapped.value
        }
    }

    func variable(_ id: Int) -> GraphVariable? { variables.first { $0.id == id } }

    func arrow(from: Int, to: Int) -> GraphArrow? { arrows.first { $0.from == from && $0.to == to } }

    // Moving a variable cannot change names, roles or arrows. Keep the validated graph during a drag.
    func moving(_ id: Int, x: Double, y: Double) throws -> Self {
        guard let index = variables.firstIndex(where: { $0.id == id }) else { throw GraphProblem.unknownVariable }
        var moved = self
        moved.variables[index].move(x: x, y: y)
        return moved
    }

    func dag() throws -> CausalGraph {
        try CausalGraph(
            variables: variables.map { CausalVariable(String($0.id), isLatent: !$0.isMeasured) },
            arrows: arrows.map { CausalArrow(String($0.from), String($0.to)) })
    }

    // dag() uses the stable integer IDs as names, even if a variable has been deleted or renamed.
    static func id(_ name: String) throws -> Int {
        guard let id = Int(name) else { throw GraphProblem.unknownVariable }
        return id
    }

    // Start at the center, then maximize the distance to the nearest variable on a 9 by 9 grid.
    func newVariable() throws -> GraphVariable {
        guard variables.count < Self.mostVariables else { throw GraphProblem.tooManyVariables }
        let used = Set(variables.map { Self.nameKey($0.name) })
        var name = "New variable"
        var suffix = 2
        while used.contains(Self.nameKey(name)) {
            name = "New variable \(suffix)"
            suffix += 1
        }
        var next = GraphVariable(id: (variables.map(\.id).max() ?? -1) + 1, name: name, x: 0.5, y: 0.5)
        var best = -1.0
        for column in 0...8 {
            for row in 0...8 {
                let x = Double(column) / 8
                let y = Double(row) / 8
                let distances = variables.map { hypot(1.6 * ($0.x - x), $0.y - y) }
                if let distance = distances.min(), distance > best {
                    best = distance
                    next.move(x: x, y: y)
                }
            }
        }
        return next
    }

    func arranged(keepingHeight: Bool = false) -> Self {
        var result = self
        if !keepingHeight { result.lines = minimumLines }
        guard variables.count > 1 else { return result }
        for (row, indices) in rows.enumerated() {
            for (column, index) in indices.enumerated() {
                result.variables[index].move(
                    x: indices.count == 1 ? 0.5 : Double(column) / Double(indices.count - 1),
                    y: rows.count == 1 ? 0.5 : Double(row) / Double(rows.count - 1))
            }
        }
        return result
    }
}
