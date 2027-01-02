import Foundation

extension GraphArrow {
    // The text alternative retains the full effect, even when the drawing needs a short label.
    var effectLabel: String {
        let value = StudyText.amount(effect)
        guard value.count > 7 else { return value }
        return effect.formatted(
            .number.locale(Locale(identifier: "en_US")).notation(.scientific).precision(.significantDigits(1...2)))
    }
}

extension StudyGraph {
    func name(_ id: Int) -> String { variable(id)?.name ?? "Unknown variable" }

    func names(_ ids: [Int]) -> String { ids.map(name).joined(separator: ", ") }
}

extension CausalChoice {
    func title(in graph: StudyGraph) -> String {
        adjusted.isEmpty ? "No adjustment" : graph.names(adjusted)
    }

    var sizeLabel: String {
        switch noSize {
        case .biased: "Does not estimate the total effect"
        case .impossible: isValid ? "Valid adjustment. Check the effects." : "Invalid adjustment. Check the effects."
        case .noEffect: "Effect too small"
        case .overLimit: "Over \(StudyText.count(CausalInputs.mostPeople)) people"
        case nil: "\(peopleNeeded.map(StudyText.count) ?? "") people"
        }
    }
}

extension CausalAnalysis {
    // The general obstacle can refer to a different set of adjustments.
    // Explain the selected regression using its own paths.
    var highlightedFault: ChoiceFault? { current.faults.first }

    func explanation(_ fault: ChoiceFault) -> String {
        let graph = inputs.graph
        let variable = graph.name(fault.variable)
        let cause = inputs.cause.map(graph.name) ?? "the cause"
        let outcome = inputs.outcome.map(graph.name) ?? "the outcome"
        switch fault.kind {
        case .reversed:
            return "\(outcome) affects \(cause). Adjusting cannot reverse the direction of this path."
        case .commonCause:
            return "\(variable) affects both \(cause) and \(outcome). This path can bias the estimate."
        case .mediator:
            return "Adjusting for \(variable) blocks a path that carries the effect of \(cause) on \(outcome)."
        case .result:
            return "\(variable) follows from \(outcome). Adjusting for a result of the outcome can bias the estimate."
        case .collider:
            return "Two arrows meet on this path. Adjusting for \(variable) opens the path and can bias the estimate."
        case .mediatorResult:
            return "\(variable) follows from a variable on the causal path. Adjusting for it can distort the estimate."
        }
    }

    func correction(_ fault: ChoiceFault) -> String? {
        guard hasAnswer, let id = fault.fix else { return nil }
        let name = inputs.graph.name(id)
        return inputs.adjusted.contains(id) ? "Stop adjusting for \(name)" : "Adjust for \(name)"
    }

    func prediction(_ item: Prediction) -> String {
        let graph = inputs.graph
        let pair = "\(graph.name(item.first)) and \(graph.name(item.second))"
        if item.alike.isEmpty { return "\(pair) should be independent." }
        let verb = item.alike.count == 1 ? "is" : "are"
        return "\(pair) should be independent when \(graph.names(item.alike)) \(verb) held fixed."
    }

    func action(_ remedy: Remedy) -> String {
        if remedy.isRandom { return "Randomly assign \(inputs.cause.map(inputs.graph.name) ?? "the cause")" }
        if let id = remedy.measured { return "Measure \(inputs.graph.name(id))" }
        return "Measure all hidden variables"
    }
}
