// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

/// What a check of a proposed total-effect adjustment found.
public enum AdjustmentCode: Sendable {
    /// The treatment or outcome is unmeasured.
    case latentEndpoint
    /// No adjustment using only measured variables identifies this effect.
    case noAdjustmentSet
    /// An input is unmeasured.
    case latentInput
    /// A noncausal path remains open between the treatment and outcome.
    case openBackDoor
    /// Holding a shared effect or its descendant fixed opens a path.
    case openedCollider
    /// Adjustment for a mediator blocks part of the total effect.
    case blockedCausalPath
    /// An input follows the outcome on a directed path.
    case outcomeDescendant
    /// An input follows an intermediate variable on a causal path.
    case mediatorDescendant
    /// The arrows imply a zero total effect. Check their direction.
    case noCausalPath
    /// An input follows the treatment but does not itself invalidate the adjustment.
    case treatmentDescendant
}

/// One reason for rejecting an adjustment or advising a closer look.
public struct AdjustmentDiagnostic: Equatable, Sendable {
    /// The rule that produced this finding.
    public let code: AdjustmentCode
    /// Relevant inputs, endpoints or measured candidates that could block the reported path.
    public let variables: [String]
    /// A path explaining this finding, if applicable.
    ///
    /// The check builds directed paths on demand. Read this property once to reuse a long path.
    public var path: CausalPath? { makePath() }
    /// Whether the finding alone leaves the check valid.
    public var isAdvisory: Bool { code == .noCausalPath || code == .treatmentDescendant }

    private let makePath: @Sendable () -> CausalPath?

    init(_ code: AdjustmentCode, _ variables: [String], path: CausalPath? = nil) {
        self.code = code
        self.variables = variables
        self.makePath = { path }
    }

    // Share the question's route tables. Copying a full path per input takes quadratic space on a chain.
    fileprivate init(
        _ code: AdjustmentCode, at node: Int, in graph: CausalGraph, from origin: [Int?], to outcome: [Int?]? = nil
    ) {
        self.code = code
        self.variables = graph.names([node])
        self.makePath = {
            var nodes = Array(route(from: node, toward: origin).reversed())
            if let outcome { nodes.append(contentsOf: route(from: node, toward: outcome).dropFirst()) }
            let names = graph.names(nodes)
            let arrows = zip(names, names.dropFirst()).map(CausalArrow.init)
            return CausalPath(variables: names, arrows: arrows, colliders: [], openingRoutes: [:])
        }
    }

    /// Two findings are equal when their codes, variables and paths match.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.code == rhs.code && lhs.variables == rhs.variables && lhs.path == rhs.path
    }
}

/// A proposed adjustment and the reasons for its verdict.
public struct AdjustmentCheck: Sendable {
    /// The proposed variables, without duplicates, in declaration order.
    public let variables: [String]
    /// Failures and advice about the proposed set.
    public let diagnostics: [AdjustmentDiagnostic]
    /// Whether adjustment for these variables identifies the total effect under the graph's assumptions.
    public var isValid: Bool { diagnostics.allSatisfy(\.isAdvisory) }
}

extension TotalEffectQuestion {
    /// Checks a proposed adjustment, using an empty array for an unadjusted comparison.
    ///
    /// An adjustment must keep causal paths intact and block noncausal paths.
    /// The check returns example paths rather than enumerating every possible path.
    public func checkAdjustment(_ variables: [String]) throws -> AdjustmentCheck {
        try Task.checkCancellation()
        let inputs = try graph.conditioning(variables, excluding: start, end).sorted()
        let names = graph.names(inputs)
        var findings = diagnostics
        guard isSupported else { return AdjustmentCheck(variables: names, diagnostics: findings) }

        var later: [Int] = []
        for i in inputs {
            try Task.checkCancellation()
            if graph.variables[i].isLatent {
                findings.append(AdjustmentDiagnostic(.latentInput, graph.names([i])))
            } else if fromMediator[i] == i {
                findings.append(
                    AdjustmentDiagnostic(.blockedCausalPath, at: i, in: graph, from: fromTreatment, to: toOutcome))
            } else if fromOutcome[i] != nil {
                findings.append(AdjustmentDiagnostic(.outcomeDescendant, at: i, in: graph, from: fromOutcome))
            } else if fromMediator[i] != nil {
                findings.append(AdjustmentDiagnostic(.mediatorDescendant, at: i, in: graph, from: fromMediator))
            } else if fromTreatment[i] != nil {
                later.append(i)
            }
        }

        let toward = try routes(from: inputs, along: backDoor.parents).previous
        func witness(allowColliders: Bool) throws -> (nodes: [Int], path: CausalPath)? {
            let trail = try backDoor.openTrail(from: start, to: end, toward: toward, allowColliders: allowColliders)
            guard let nodes = trail?.nodes else { return nil }
            return (nodes, graph.path(nodes, toward: toward))
        }
        var open = try witness(allowColliders: true)
        var collider: CausalPath?
        if let path = open?.path, !path.colliders.isEmpty {
            collider = path
            open = try witness(allowColliders: false)
        }

        // Removing causal arrows can also hide a collider. Check the original graph for
        // an explanation and distinguish its activators from harmless later inputs.
        var activators: Set<Int> = []
        if !inputs.isEmpty && (open != nil || collider != nil || inputs.contains(where: forbidden)) {
            let needAll = !later.isEmpty && inputs.count > 1
            if collider == nil || needAll {
                let found = try colliderPaths(given: inputs, findAll: needAll)
                collider = collider ?? found.path
                activators = found.activators
            }
        }
        if let open {
            let blockers = open.nodes.filter {
                $0 != start && $0 != end && !graph.variables[$0].isLatent && !forbidden($0)
            }
            findings.append(AdjustmentDiagnostic(.openBackDoor, graph.names(blockers), path: open.path))
        }
        if let collider {
            let roots = try collider.colliders.map(graph.index)
            let opened = try routes(from: roots, along: graph.links.children).previous
            let members = inputs.filter { opened[$0] != nil }
            findings.append(AdjustmentDiagnostic(.openedCollider, graph.names(members), path: collider))
        }
        for i in later where collider == nil || (inputs.count > 1 && !activators.contains(i)) {
            findings.append(AdjustmentDiagnostic(.treatmentDescendant, at: i, in: graph, from: fromTreatment))
        }
        return AdjustmentCheck(variables: names, diagnostics: findings)
    }

    // A collider needs two routes entering by different parents. Give each variable capacity
    // one so that the routes cannot overlap and turn a detour into a false explanation.
    private func colliderPaths(given inputs: [Int], findAll: Bool) throws -> (path: CausalPath?, activators: Set<Int>) {
        let links = graph.links
        let toward = try routes(from: inputs, along: links.parents).previous
        var witness: CausalPath?
        var active: [Int] = []
        for collider in graph.variables.indices {
            try Task.checkCancellation()
            guard collider != start, collider != end, toward[collider] != nil,
                links.parents[collider].lazy.filter({ toward[$0] != $0 }).prefix(2).count == 2
            else { continue }

            var flow = FlowNetwork(count: 2 * graph.variables.count, sink: 2 * collider)
            for i in graph.variables.indices {
                try Task.checkCancellation()
                flow.connect(2 * i, 2 * i + 1)
                // Visit parents before children, each in arrow order. Neither endpoint
                // can be an intermediate variable on the other endpoint's route.
                for parent in links.parents[i]
                where parent != start && parent != end && parent != collider && toward[parent] != parent {
                    flow.connect(2 * i + 1, 2 * parent)
                }
                // A downward step must lead to the target collider or to an earlier
                // turn at an open collider. In both cases the child reaches a fixed input.
                guard toward[i] != i else { continue }
                for child in links.children[i] where child != start && child != end && toward[child] != nil {
                    flow.connect(2 * i + 1, 2 * child)
                }
            }
            // As in .NET, find the treatment route first. The outcome search can reroute it.
            guard try flow.sendUnit(from: 2 * start), try flow.sendUnit(from: 2 * end) else { continue }
            if witness == nil {
                let nodes =
                    flow.route(from: start, to: collider) + [collider] + flow.route(from: end, to: collider).reversed()
                witness = graph.path(nodes, toward: toward)
            }
            if !findAll { break }
            active.append(collider)
        }
        let activators = try routes(from: active, along: links.children).order
        return (witness, Set(activators))
    }
}
