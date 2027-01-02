// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicCausal

enum AnalysisError: Error {
    case incompleteInputs, unexpectedDiagnostic
}

actor CausalAnalyst {
    // Treat a residual effect from rounding on canceling paths as zero for the size search.
    static let smallestEffect = 1e-9
    private var last: CausalAnalysis?

    func analyze(_ inputs: CausalInputs) throws -> CausalAnalysis {
        try Task.checkCancellation()
        let result: CausalAnalysis
        if var cached = last, inputs.hasSameResults(as: cached.inputs) {
            cached.inputs = inputs
            // Preserve the new positions when applying a previously calculated remedy.
            for index in cached.remedies.indices {
                let remedy = cached.remedies[index].inputs
                var variables = remedy.graph.variables
                for i in variables.indices {
                    variables[i].x = inputs.graph.variables[i].x
                    variables[i].y = inputs.graph.variables[i].y
                }
                let graph = try StudyGraph(variables: variables, arrows: remedy.graph.arrows, lines: inputs.graph.lines)
                cached.remedies[index].inputs = try remedy.replacing(graph: graph, adjusted: remedy.adjusted)
            }
            result = cached
        } else {
            result = try Study(inputs).analyze()
        }
        try Task.checkCancellation()
        last = result
        return result
    }
}

private struct Study {
    let inputs: CausalInputs
    let cause: Int
    let outcome: Int
    let people: Int
    let target: Double
    let question: TotalEffectQuestion
    let candidates: [Int]
    let measuredCauses: Set<Int>
    let effectArrows: [GraphArrow]
    let model: LinearModel?
    let impossible: LinearModel.Impossible?

    init(_ inputs: CausalInputs) throws {
        guard inputs.problems.isEmpty, let cause = inputs.cause, let outcome = inputs.outcome,
            let people = inputs.people, let percent = inputs.targetPercent
        else { throw AnalysisError.incompleteInputs }
        self.inputs = inputs
        self.cause = cause
        self.outcome = outcome
        self.people = Int(people)
        target = percent / 100
        let graph = inputs.graph
        let dag = try graph.dag()
        question = try dag.totalEffect(of: String(cause), on: String(outcome))
        candidates = graph.variables.filter { $0.isMeasured && $0.id != cause && $0.id != outcome }.map(\.id)
        let upstream = try Set(dag.ancestors(of: String(cause)).map(StudyGraph.id))
        let downstream = try Set(dag.descendants(of: String(cause)).map(StudyGraph.id))
        let beforeOutcome = try Set(dag.ancestors(of: String(outcome)).map(StudyGraph.id))
        measuredCauses = Set(candidates).intersection(upstream.union(beforeOutcome)).subtracting(downstream)
        effectArrows = graph.arrows.filter {
            ($0.from == cause || downstream.contains($0.from)) && ($0.to == outcome || beforeOutcome.contains($0.to))
        }
        do {
            model = try LinearModel(graph: graph, order: dag.topologicalOrder.map(StudyGraph.id))
            impossible = nil
        } catch let problem as LinearModel.Impossible {
            model = nil
            impossible = problem
        }
    }

    func analyze() throws -> CausalAnalysis {
        let count = 1 << candidates.count
        let choices: [CausalChoice]
        if candidates.count <= 10 {
            choices = try (0..<count).map { mask in
                let adjusted = candidates.indices.filter { mask & (1 << $0) != 0 }.map { candidates[$0] }
                return try compare(adjusted)
            }
        } else {
            let sets = try candidates.map { Set([$0]) } + [[], inputs.adjusted] + validSets()
            var seen: Set<Set<Int>> = []
            choices = try sets.filter { seen.insert($0).inserted }.map { try compare(candidates.filter($0.contains)) }
        }
        let hasAnswer = try question.hasAdjustmentSet()
        let report = try question.graph.independencies(limit: 100)
        let predictions = try report.statements.map { statement in
            try CausalAnalysis.Prediction(
                first: StudyGraph.id(statement.first), second: StudyGraph.id(statement.second),
                alike: statement.given.map(StudyGraph.id))
        }
        let selected = candidates.filter(inputs.adjusted.contains)
        guard let current = choices.first(where: { $0.adjusted == selected }) else {
            throw AnalysisError.incompleteInputs
        }
        var obstacle: ChoiceFault?
        if !hasAnswer {
            // Adjusting for every measured cause that precedes treatment works if any set can.
            // When it fails, prefer a path that no measured variable can block.
            let adjusted = candidates.filter(measuredCauses.contains)
            let faults = choices.first { $0.adjusted == adjusted }?.faults ?? []
            obstacle = faults.first { $0.fix == nil } ?? faults.first
            obstacle?.fix = nil
        }
        return try CausalAnalysis(
            inputs: inputs, impossible: impossible, effect: model?.effect(of: cause, on: outcome),
            effectArrows: effectArrows, current: current, choices: choices.sorted { $0.precedes($1) },
            choiceCount: count, hasAnswer: hasAnswer, obstacle: obstacle,
            frontDoor: hasAnswer ? nil : frontDoor(),
            remedies: hasAnswer ? [] : remedies(), predictions: predictions, hasAllPredictions: report.isComplete)
    }

    private func frontDoor() throws -> FrontDoorAnalysis? {
        guard let model, let found = try question.findFrontDoorSet() else { return nil }
        // At most 13 candidates in Study Designer. Try the smallest subsets first,
        // breaking ties by the same declaration-order bit mask as the .NET sample.
        for count in 1...found.count {
            for mask in 1..<(1 << found.count) where mask.nonzeroBitCount == count {
                try Task.checkCancellation()
                let subset = found.indices.filter { mask & (1 << $0) != 0 }.map { found[$0] }
                guard try question.checkFrontDoor(subset).isValid else { continue }
                let ids = try subset.map(StudyGraph.id)
                let onPath = Set(effectArrows.map(\.to))
                let carriers = ids.filter(onPath.contains)
                let steps = try carriers.map { id in
                    let first = try model.regress(cause: cause, outcome: id, adjusted: [])
                    // Hold the cause and every other member fixed. This gives the
                    // carrier's coefficient in the same joint outcome regression.
                    let last = try model.regress(
                        cause: id, outcome: outcome,
                        adjusted: [cause] + ids.filter { $0 != id })
                    return FrontDoorAnalysis.Step(
                        variable: id, fromCause: first.coefficient, toOutcome: last.coefficient)
                }
                return FrontDoorAnalysis(
                    cause: cause, outcome: outcome, steps: steps,
                    others: ids.filter { !onPath.contains($0) })
            }
        }
        throw AnalysisError.unexpectedDiagnostic
    }

    private func validSets() throws -> [Set<Int>] {
        var sets = try question.minimalAdjustmentSets(limit: 50).sets
        if let optimal = try question.optimalAdjustmentSet() { sets.append(optimal) }
        return try sets.map { try Set($0.map(StudyGraph.id)) } + [measuredCauses]
    }

    private func compare(_ adjusted: [Int]) throws -> CausalChoice {
        try Task.checkCancellation()
        let check = try question.checkAdjustment(adjusted.map(String.init))
        let faults = try ChoiceFault.reasons(check, graph: inputs.graph, cause: cause, outcome: outcome)
        var choice = CausalChoice(adjusted: adjusted, faults: faults)
        guard let model else { return choice }

        let (effect, spread) = try model.regress(cause: cause, outcome: outcome, adjusted: adjusted)
        let test = RegressionTest(spread: spread, adjusted: adjusted.count, level: CausalInputs.level)
        choice.finds = effect
        choice.spread = spread
        choice.power = try test.power(size: people, effect: abs(effect))
        if check.isValid && abs(effect) > CausalAnalyst.smallestEffect {
            choice.peopleNeeded = try test.findSize(
                target: target, effect: abs(effect), largestSize: CausalInputs.mostPeople
            ).size
        }
        return choice
    }

    private func remedies() throws -> [CausalAnalysis.Remedy] {
        let hidden = inputs.graph.variables.filter { !$0.isMeasured }.map(\.id)
        func measure(_ ids: [Int]) throws -> StudyGraph {
            var variables = inputs.graph.variables
            for i in variables.indices where ids.contains(variables[i].id) {
                variables[i].isMeasured = true
            }
            return try StudyGraph(variables: variables, arrows: inputs.graph.arrows, lines: inputs.graph.lines)
        }
        var result = try hidden.compactMap { try remedy(measure([$0]), measured: $0, random: false) }
        if result.isEmpty, hidden.count > 1, let all = try remedy(measure(hidden), measured: nil, random: false) {
            result.append(all)
        }
        if let graph = try model?.randomized(cause: cause), let random = try remedy(graph, measured: nil, random: true)
        {
            result.append(random)
        }
        return result
    }

    // A remedy only needs its best valid choice. Do not recursively search for more remedies.
    private func remedy(_ graph: StudyGraph, measured: Int?, random: Bool) throws -> CausalAnalysis.Remedy? {
        let study = try Study(inputs.replacing(graph: graph, adjusted: inputs.adjusted))
        let choices = try study.validSets().map { try study.compare(study.candidates.filter($0.contains)) }
        guard let best = choices.min(by: { $0.precedes($1) }), best.isValid else { return nil }
        let changed = try inputs.replacing(graph: graph, adjusted: Set(best.adjusted))
        return CausalAnalysis.Remedy(measured: measured, isRandom: random, inputs: changed, choice: best)
    }
}
