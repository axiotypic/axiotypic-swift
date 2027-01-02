// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

struct FrontDoorAnalysis: Sendable {
    struct Step: Sendable {
        let variable: Int
        let fromCause: Double
        let toOutcome: Double
    }

    let cause: Int
    let outcome: Int
    let steps: [Step]
    // These variables enter the outcome regression but carry none of the effect.
    let others: [Int]

    var carriers: [Int] { steps.map(\.variable) }
    var finds: Double { steps.reduce(0) { $0 + $1.fromCause * $1.toOutcome } }
}

private extension StudyGraph {
    // A variable can have a name like "Practice + homework". Keep it distinct
    // from two predictors and escape any quotation marks inside the name.
    func term(_ id: Int) -> String {
        let label = name(id)
        return label.contains(where: { "+~=,\"".contains($0) }) ? String(reflecting: label) : label
    }
}

extension FrontDoorAnalysis {
    struct Regression {
        let response: Int
        let predictors: [Int]
        let coefficients: [(variable: Int, value: Double)]

        func equation(in graph: StudyGraph) -> String {
            graph.term(response) + " ~ " + predictors.map(graph.term).joined(separator: " + ")
        }

        func keep(in graph: StudyGraph) -> String {
            coefficients.map { "\(graph.term($0.variable)) = \(StudyText.amount($0.value))" }.joined(separator: ", ")
        }
    }

    var regressions: [Regression] {
        let first = steps.map {
            Regression(response: $0.variable, predictors: [cause], coefficients: [(cause, $0.fromCause)])
        }
        return first + [
            Regression(
                response: outcome, predictors: [cause] + carriers + others,
                coefficients: steps.map { ($0.variable, $0.toOutcome) })
        ]
    }

    func assumptions(in graph: StudyGraph) -> String {
        let names = carriers.map(graph.term).joined(separator: ", ")
        let start = graph.term(cause)
        let end = graph.term(outcome)
        let through = steps.count == 1 ? names : "at least one of these variables (\(names))"
        let member = steps.count == 1 ? names : "any of them"
        return "Check that every causal path from \(start) to \(end) passes through \(through). "
            + "Could an omitted variable affect \(member) and also affect \(start) or \(end)? If so, check the graph again."
    }

    var explanation: String {
        let how =
            steps.count == 1
            ? "Multiply the two coefficients."
            : "For each intermediate variable, multiply its two coefficients. Add the products."
        return "\(how) In a large study, these regressions estimate the total effect as \(StudyText.amount(finds))."
    }
}
