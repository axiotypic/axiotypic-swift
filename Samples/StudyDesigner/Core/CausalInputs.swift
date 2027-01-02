// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

// An unfinished question can be edited and saved. Only the analysis needs every field.
struct CausalInputs: Equatable, Sendable {
    static let mostPeople = 100_000
    static let level = 0.025

    enum Field: String, Sendable {
        case cause, outcome, people, targetPercent
    }

    let graph: StudyGraph
    let cause: Int?
    let outcome: Int?
    let adjusted: Set<Int>
    let people: Double?
    let targetPercent: Double?

    init(
        graph: StudyGraph, cause: Int? = nil, outcome: Int? = nil, adjusted: Set<Int> = [],
        people: Double? = 150, targetPercent: Double? = 80
    ) throws {
        if let cause, cause == outcome { throw GraphProblem.causeIsOutcome }
        for id in [cause, outcome].compactMap({ $0 }) where graph.variable(id) == nil {
            throw GraphProblem.unknownVariable
        }
        for id in adjusted {
            guard let variable = graph.variable(id) else { throw GraphProblem.unknownVariable }
            guard variable.isMeasured && id != cause && id != outcome else { throw GraphProblem.cannotAdjust }
        }
        self.graph = graph
        self.cause = cause
        self.outcome = outcome
        self.adjusted = adjusted
        self.people = people?.isFinite == true ? people : nil
        self.targetPercent = targetPercent?.isFinite == true ? targetPercent : nil
    }

    var causeChoices: [GraphVariable] { choices(selected: cause, other: outcome) }
    var outcomeChoices: [GraphVariable] { choices(selected: outcome, other: cause) }

    private func choices(selected: Int?, other: Int?) -> [GraphVariable] {
        graph.variables.filter {
            ($0.isMeasured || $0.id == selected) && (selected != nil || $0.id != other)
        }
    }

    var problems: [Field] {
        var fields: [Field] = []
        if cause == nil { fields.append(.cause) }
        if outcome == nil { fields.append(.outcome) }
        if let cause, graph.variable(cause)?.isMeasured != true { fields.append(.cause) }
        if let outcome, graph.variable(outcome)?.isMeasured != true { fields.append(.outcome) }
        let count = people ?? 0
        if count.rounded() != count || !(20...Double(Self.mostPeople)).contains(count) { fields.append(.people) }
        let target = targetPercent ?? 0
        if target / 100 <= Self.level || target > 99.9 { fields.append(.targetPercent) }
        return fields
    }

    // Reuse the analysis when only the drawing changed.
    func hasSameResults(as other: Self) -> Bool {
        cause == other.cause && outcome == other.outcome && people == other.people
            && targetPercent == other.targetPercent && adjusted == other.adjusted
            && graph.arrows == other.graph.arrows
            && graph.variables.elementsEqual(other.graph.variables) {
                $0.id == $1.id && $0.isMeasured == $1.isMeasured && $0.name.utf8.elementsEqual($1.name.utf8)
            }
    }

    func replacing(graph: StudyGraph, adjusted: Set<Int>) throws -> Self {
        try Self(
            graph: graph, cause: cause, outcome: outcome, adjusted: adjusted,
            people: people, targetPercent: targetPercent)
    }

    func applying(_ edit: GraphEdit) throws -> Self {
        var variables = graph.variables
        var arrows = graph.arrows
        var cause = cause
        var outcome = outcome
        var adjusted = adjusted
        var people = people
        var targetPercent = targetPercent

        func variable(_ id: Int) throws -> Int {
            guard let index = variables.firstIndex(where: { $0.id == id }) else { throw GraphProblem.unknownVariable }
            return index
        }
        func arrow(_ from: Int, _ to: Int) throws -> Int {
            guard let index = arrows.firstIndex(where: { $0.from == from && $0.to == to }) else {
                throw GraphProblem.unknownArrow
            }
            return index
        }

        switch edit {
        case .addVariable, .addNamedVariable:
            var new = try graph.newVariable()
            if case .addNamedVariable(let name) = edit { new.name = name }
            variables.append(new)
        case .move(let id, let x, let y):
            return try replacing(graph: graph.moving(id, x: x, y: y), adjusted: adjusted)
        case .rename(let id, let name):
            variables[try variable(id)].name = name
        case .measure(let id, let measured):
            variables[try variable(id)].isMeasured = measured
            if !measured { adjusted.remove(id) }
        case .removeVariable(let id):
            variables.remove(at: try variable(id))
            arrows.removeAll { $0.from == id || $0.to == id }
            if cause == id { cause = nil }
            if outcome == id { outcome = nil }
            adjusted.remove(id)
        case .arrange:
            return try replacing(graph: graph.arranged(), adjusted: adjusted)
        case .addArrow(let from, let to, let effect):
            arrows.append(GraphArrow(from: from, to: to, effect: effect))
        case .effect(let from, let to, let value):
            arrows[try arrow(from, to)].effect = value
        case .removeArrow(let from, let to):
            arrows.remove(at: try arrow(from, to))
        case .reconnect(let from, let to, let newFrom, let newTo, let effect):
            let index = try arrow(from, to)
            arrows[index] = GraphArrow(from: newFrom, to: newTo, effect: effect ?? arrows[index].effect)
        case .reverse(let from, let to):
            return try applying(.reconnect(from, to, from: to, to: from))
        case .cause(let id):
            if let id {
                if id == outcome { outcome = cause }
                adjusted.remove(id)
            }
            cause = id
        case .outcome(let id):
            if let id {
                if id == cause { cause = outcome }
                adjusted.remove(id)
            }
            outcome = id
        case .adjust(let id, let include):
            if include { adjusted.insert(id) } else { adjusted.remove(id) }
        case .people(let value): people = value
        case .targetPercent(let value): targetPercent = value
        }

        return try Self(
            graph: StudyGraph(variables: variables, arrows: arrows, lines: graph.lines), cause: cause, outcome: outcome,
            adjusted: adjusted, people: people, targetPercent: targetPercent)
    }
}

enum GraphEdit: Sendable {
    case addVariable
    case addNamedVariable(String)
    case move(Int, x: Double, y: Double)
    case rename(Int, String)
    case measure(Int, Bool)
    case removeVariable(Int)
    case arrange
    case addArrow(Int, Int, effect: Double = StudyGraph.initialEffect)
    case effect(Int, Int, Double)
    case removeArrow(Int, Int)
    case reconnect(Int, Int, from: Int, to: Int, effect: Double? = nil)
    case reverse(Int, Int)
    case cause(Int?)
    case outcome(Int?)
    case adjust(Int, Bool)
    case people(Double?)
    case targetPercent(Double?)
}
