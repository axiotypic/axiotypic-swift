// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

extension CausalGraph {
    /// Asks about the effect of a cause on an outcome, including effects through intermediate variables.
    public func totalEffect(of treatment: String, on outcome: String) throws -> TotalEffectQuestion {
        let (first, second) = try endpoints(treatment, outcome)
        return try TotalEffectQuestion(self, start: first, end: second)
    }
}

/// A total effect and the graph information shared across checks of different adjustments.
public struct TotalEffectQuestion: Sendable {
    /// The graph whose arrows the question assumes.
    public let graph: CausalGraph
    /// The proposed cause.
    public let treatment: String
    /// The response to the cause.
    public let outcome: String
    /// Whether at least one directed path leads from the treatment to the outcome.
    public var hasCausalPath: Bool { toOutcome[start] != nil }
    /// Whether both endpoints are measured.
    ///
    /// This alone does not guarantee a valid adjustment.
    public var isSupported: Bool { !graph.variables[start].isLatent && !graph.variables[end].isLatent }

    let start: Int
    let end: Int
    let backDoor: Links
    let fromTreatment: [Int?]
    let toOutcome: [Int?]
    let fromOutcome: [Int?]
    let fromMediator: [Int?]

    init(_ graph: CausalGraph, start: Int, end: Int) throws {
        self.graph = graph
        self.start = start
        self.end = end
        treatment = graph.variables[start].name
        outcome = graph.variables[end].name
        let forward = try routes(from: [start], along: graph.links.children).previous
        let backward = try routes(from: [end], along: graph.links.parents).previous
        fromTreatment = forward
        toOutcome = backward

        // When there is no causal path, a descendant of the outcome may be a necessary control.
        let mediators = graph.variables.indices.filter {
            $0 != start && $0 != end && forward[$0] != nil && backward[$0] != nil
        }
        fromMediator = try routes(from: mediators, along: graph.links.children).previous
        fromOutcome = try routes(from: backward[start] == nil ? [] : [end], along: graph.links.children).previous

        // The proper back-door graph omits only the first arrow of each causal path.
        var links = graph.links
        for child in graph.links.children[start] where backward[child] != nil {
            try Task.checkCancellation()
            links.parents[child].removeAll { $0 == start }
        }
        links.children[start].removeAll { backward[$0] != nil }
        backDoor = links
    }

    func forbidden(_ i: Int) -> Bool { fromOutcome[i] != nil || fromMediator[i] != nil }

    var diagnostics: [AdjustmentDiagnostic] {
        if !isSupported {
            return [start, end].filter { graph.variables[$0].isLatent }.map {
                AdjustmentDiagnostic(.latentEndpoint, graph.names([$0]))
            }
        }
        return hasCausalPath ? [] : [AdjustmentDiagnostic(.noCausalPath, [treatment, outcome])]
    }

    private func search() throws -> Separators {
        try Separators(graph, links: backDoor, first: start, second: end, forbidden: forbidden)
    }

    /// Tests whether any set of measured variables identifies the total effect by adjustment.
    public func hasAdjustmentSet() throws -> Bool {
        try Task.checkCancellation()
        return try isSupported && search().exists()
    }

    /// Finds one minimal set in linear time without searching for alternatives.
    ///
    /// An empty set means that no adjustment is needed. Nil means no set was found.
    public func findAdjustmentSet() throws -> [String]? {
        try Task.checkCancellation()
        guard isSupported, let members = try search().firstMinimal() else { return nil }
        return graph.names(members)
    }

    /// Lists sets with no dispensable member.
    ///
    /// Minimal sets need not all have the same size.
    ///
    /// A zero limit still checks existence. A negative limit throws. The search checks for task cancellation.
    public func minimalAdjustmentSets(limit: Int) throws -> AdjustmentSets {
        guard limit >= 0 else { throw CausalGraphError.negativeLimit }
        try Task.checkCancellation()
        guard isSupported else {
            return AdjustmentSets(sets: [], hasAdjustmentSet: false, isComplete: false, diagnostics: diagnostics)
        }
        let search = try search()
        let result = try search.minimal(limit: limit)
        let exists = !result.sets.isEmpty || !result.complete
        let findings =
            exists ? diagnostics : diagnostics + [AdjustmentDiagnostic(.noAdjustmentSet, [treatment, outcome])]
        let sets = try result.sets.map { members in
            try Task.checkCancellation()
            return graph.names(members)
        }
        try Task.checkCancellation()
        return AdjustmentSets(sets: sets, hasAdjustmentSet: exists, isComplete: result.complete, diagnostics: findings)
    }

    /// Returns the graph's optimal adjustment set when available.
    ///
    /// The candidates are the parents of the outcome and intermediate variables along causal paths,
    /// excluding the treatment and forbidden variables. Returns nil if there is no causal path, an
    /// endpoint is unmeasured, or these candidates fail the adjustment check. Other sets may still work.
    ///
    /// Optimality refers to the large-sample variance of a least-squares estimate in a fully
    /// observed linear model. It does not mean the set has the fewest variables.
    public func optimalAdjustmentSet() throws -> [String]? {
        try Task.checkCancellation()
        guard isSupported && hasCausalPath else { return nil }
        var members: Set<Int> = []
        for i in graph.variables.indices where i == end || fromMediator[i] == i {
            try Task.checkCancellation()
            for parent in graph.links.parents[i] where parent != start && !forbidden(parent) {
                members.insert(parent)
            }
        }
        let check = try checkAdjustment(graph.names(members.sorted()))
        return check.isValid ? check.variables : nil
    }
}

/// The result of a bounded search for minimal adjustment sets.
public struct AdjustmentSets: Sendable {
    /// Each inner array lists names in declaration order.
    ///
    /// An empty inner array means no adjustment is required.
    public let sets: [[String]]
    /// Whether an adjustment exists, even if the limit is zero.
    public let hasAdjustmentSet: Bool
    /// Whether the list contains all minimal sets.
    ///
    /// False for an unsupported question.
    public let isComplete: Bool
    /// Advice about the question or reasons why no set is available.
    public let diagnostics: [AdjustmentDiagnostic]
}
