// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicCausal

struct CausalAnalysis: Sendable {
    var inputs: CausalInputs
    let impossible: LinearModel.Impossible?
    let effect: Double?
    let effectArrows: [GraphArrow]
    let current: CausalChoice
    let choices: [CausalChoice]
    let choiceCount: Int
    // Whether any measured adjustment works. A front-door analysis is a separate option.
    let hasAnswer: Bool
    let obstacle: ChoiceFault?
    let frontDoor: FrontDoorAnalysis?
    var remedies: [Remedy]
    let predictions: [Prediction]
    let hasAllPredictions: Bool

    var effectWarning: String? {
        guard let impossible else { return nil }
        let variable = inputs.graph.name(impossible.variable)
        return "The effects explain more than 99.9% of the variation in \(variable). Check the arrow effects on Edit."
    }

    var hasAllChoices: Bool { choices.count == choiceCount }
    var best: CausalChoice? { choices.first(where: \.isValid) }
    var mainFault: ChoiceFault? { obstacle ?? current.faults.first }

    struct Remedy: Sendable {
        // A nil variable without random assignment means measuring all hidden variables.
        let measured: Int?
        let isRandom: Bool
        var inputs: CausalInputs
        let choice: CausalChoice
    }

    struct Prediction: Sendable {
        let first: Int
        let second: Int
        let alike: [Int]
    }
}

struct CausalChoice: Equatable, Sendable {
    let adjusted: [Int]
    let faults: [ChoiceFault]
    var finds: Double?
    var spread: Double?
    var power: Double?
    var peopleNeeded: Int?

    var isValid: Bool { faults.isEmpty }

    enum NoSize: String {
        case impossible, biased, noEffect, overLimit
    }

    var noSize: NoSize? {
        guard let finds else { return .impossible }
        guard isValid else { return .biased }
        guard abs(finds) > CausalAnalyst.smallestEffect else { return .noEffect }
        return peopleNeeded == nil ? .overLimit : nil
    }

    // Keep enumeration order for exact ties. Power only breaks ties between valid choices.
    func precedes(_ other: Self) -> Bool {
        if isValid != other.isValid { return isValid }
        if peopleNeeded != other.peopleNeeded { return (peopleNeeded ?? Int.max) < (other.peopleNeeded ?? Int.max) }
        if isValid, let power, let otherPower = other.power {
            let left = (power * 1e12).rounded(.toNearestOrEven)
            let right = (otherPower * 1e12).rounded(.toNearestOrEven)
            if left != right { return left > right }
        }
        return adjusted.count < other.adjusted.count
    }
}

struct ChoiceFault: Equatable, Sendable {
    // The order determines which fault to explain first.
    enum Kind: Int {
        case reversed, commonCause, mediator, result, collider, mediatorResult
    }

    let kind: Kind
    let variable: Int
    let sources: [Int]
    var arrows: [GraphArrow]
    var fix: Int?

    static func reasons(
        _ check: AdjustmentCheck, graph: StudyGraph, cause: Int, outcome: Int
    ) throws -> [Self] {
        var faults: [Self] = []
        for diagnostic in check.diagnostics where !diagnostic.isAdvisory {
            let fault = try describe(diagnostic, graph: graph, cause: cause, outcome: outcome)
            // A consequence of the outcome can also be a collider. Keep the more specific
            // explanation but show both arms of the path opened by adjusting for it.
            if let index = faults.firstIndex(where: { $0.kind == .result && $0.variable == fault.variable }) {
                if fault.kind == .collider { faults[index].arrows = fault.arrows }
            } else {
                faults.append(fault)
            }
        }
        return faults.sorted { $0.kind.rawValue < $1.kind.rawValue }
    }

    private static func describe(
        _ diagnostic: AdjustmentDiagnostic, graph: StudyGraph, cause: Int, outcome: Int
    ) throws -> Self {
        guard let path = diagnostic.path else { throw AnalysisError.unexpectedDiagnostic }
        let arrows = try path.arrows.map { edge in
            guard let arrow = try graph.arrow(from: StudyGraph.id(edge.from), to: StudyGraph.id(edge.to))
            else { throw GraphProblem.unknownArrow }
            return arrow
        }
        let variables = try diagnostic.variables.map(StudyGraph.id)
        let route = try path.variables.map(StudyGraph.id)
        if diagnostic.code == .openBackDoor {
            // The first variable without an incoming arrow on this path affects both ends.
            guard let source = route.first(where: { id in !arrows.contains { $0.to == id } })
            else { throw AnalysisError.unexpectedDiagnostic }
            return Self(
                kind: source == outcome ? .reversed : .commonCause, variable: source, sources: [], arrows: arrows,
                fix: variables.contains(source) ? source : variables.first)
        }

        guard let variable = variables.first else { throw AnalysisError.unexpectedDiagnostic }
        func remove(_ kind: Kind, sources: [Int]) -> Self {
            Self(kind: kind, variable: variable, sources: sources, arrows: arrows, fix: variable)
        }
        switch diagnostic.code {
        case .blockedCausalPath:
            return remove(.mediator, sources: [])
        case .outcomeDescendant:
            // Does the cause also reach this variable without going through the outcome?
            var reached: Set<Int> = [cause]
            var pending = [cause]
            while let id = pending.popLast() {
                for arrow in graph.arrows
                where arrow.from == id && arrow.to != outcome && reached.insert(arrow.to).inserted {
                    pending.append(arrow.to)
                }
            }
            return remove(.result, sources: reached.contains(variable) ? [cause, outcome] : [outcome])
        case .mediatorDescendant:
            return remove(.mediatorResult, sources: Array(route.prefix(1)))
        case .openedCollider:
            guard let collider = path.colliders.first, let i = path.variables.firstIndex(of: collider),
                i > 0, i + 1 < route.count
            else { throw AnalysisError.unexpectedDiagnostic }
            return remove(.collider, sources: [route[i - 1], route[i + 1]])
        default:
            throw AnalysisError.unexpectedDiagnostic
        }
    }
}
