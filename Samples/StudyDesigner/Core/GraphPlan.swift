// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import Foundation

struct RegressionDesign: Equatable, Sendable {
    let cause, outcome: String
    let adjusted: [String]
    let spread: Double
    let lowersOutcome: Bool

    // Saved graphs can distinguish two spellings that Swift String considers equal.
    // Keep the exact names in the planner cache, reports and generated code.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.spread == rhs.spread && lhs.lowersOutcome == rhs.lowersOutcome
            && lhs.cause.utf8.elementsEqual(rhs.cause.utf8) && lhs.outcome.utf8.elementsEqual(rhs.outcome.utf8)
            && lhs.adjusted.elementsEqual(rhs.adjusted) { $0.utf8.elementsEqual($1.utf8) }
    }

    var explanation: String {
        let change = lowersOutcome ? "a decrease" : "an increase"
        let adjustment = adjusted.isEmpty ? "No adjustment." : "Adjust for \(adjusted.joined(separator: ", "))."
        return "A gain means \(change) in \(outcome) for one standard deviation more of \(cause). \(adjustment)"
    }
}

extension CausalAnalysis {
    // Take a snapshot of the selected regression. Never substitute the top-ranked choice.
    func plan(from previous: StudyInputs) -> StudyInputs? {
        guard current.isValid, let spread = current.spread, spread.isFinite, spread > 0,
            let effect, abs(effect) > CausalAnalyst.smallestEffect,
            let cause = inputs.cause.flatMap(inputs.graph.variable),
            let outcome = inputs.outcome.flatMap(inputs.graph.variable),
            let people = inputs.people, let target = inputs.targetPercent
        else { return nil }

        let regression = RegressionDesign(
            cause: cause.name, outcome: outcome.name,
            adjusted: current.adjusted.compactMap { inputs.graph.variable($0)?.name },
            spread: spread, lowersOutcome: effect < 0)
        let points = previous.points(for: abs(effect))
        let gain = rounded(abs(effect) * points)
        let result = StudyInputs(
            design: .regression, regression: regression, claim: .gainOnly,
            gain: String(gain), spread: String(points), uncertain: previous.uncertain,
            gainSpread: String(max(StudyInputs.minimumRegressionGain, rounded(gain / 2))),
            level: String(CausalInputs.level), size: String(Int(people)), target: String(target))
        return result.request == nil ? nil : result
    }

    // Match the amounts .NET puts in the form. Keep six decimal places, or six significant
    // digits for small gains. The graph and its saved effects retain their original precision.
    private func rounded(_ amount: Double) -> Double {
        let places = min(15, max(6, 5 - floor(log10(amount))))
        let factor = pow(10.0, places)
        return (amount * factor).rounded(.toNearestOrEven) / factor
    }
}

extension CausalInputs {
    static func tutoring() throws -> Self {
        let names = ["Prior grade", "Exam version", "Distance", "Tutoring", "Practice", "Score", "Survey reply"]
        // Keep the direct path clear of Practice, as in the shared tutoring example.
        let positions = [(0.5, 0.0), (1.0, 0.02), (0.0, 0.02), (0.16, 0.37), (0.5, 0.68), (0.84, 0.37), (0.5, 1.0)]
        let variables = names.enumerated().map { index, name in
            GraphVariable(id: index, name: name, x: positions[index].0, y: positions[index].1)
        }
        let arrows: [(Int, Int, Double)] = [
            (0, 3, 0.4), (2, 3, -0.4), (3, 4, 0.4), (0, 5, 0.4), (1, 5, 0.45),
            (4, 5, 0.2), (3, 5, 0.12), (3, 6, 0.3), (5, 6, 0.3),
        ]
        let graph = try StudyGraph(
            variables: variables, arrows: arrows.map { GraphArrow(from: $0, to: $1, effect: $2) })
        return try Self(graph: graph, cause: 3, outcome: 5, adjusted: [0, 1])
    }
}
