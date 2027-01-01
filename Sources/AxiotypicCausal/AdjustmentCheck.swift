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
    public let path: CausalPath?
    /// Whether the finding alone leaves the check valid.
    public var isAdvisory: Bool { code == .noCausalPath || code == .treatmentDescendant }

    init(_ code: AdjustmentCode, _ variables: [String], path: CausalPath? = nil) {
        self.code = code
        self.variables = variables
        self.path = path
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
        let inputs = try graph.conditioning(variables, excluding: start, end)
        let names = graph.names(inputs)
        var findings = diagnostics
        guard isSupported else { return AdjustmentCheck(variables: names, diagnostics: findings) }

        var later: [Int] = []
        for i in inputs {
            try Task.checkCancellation()
            let member = graph.names([i])
            if graph.variables[i].isLatent {
                findings.append(AdjustmentDiagnostic(.latentInput, member))
            } else if fromMediator[i] == i {
                let path =
                    route(from: i, toward: fromTreatment).reversed() + route(from: i, toward: toOutcome).dropFirst()
                findings.append(AdjustmentDiagnostic(.blockedCausalPath, member, path: graph.path(Array(path))))
            } else if fromOutcome[i] != nil {
                let path = route(from: i, toward: fromOutcome).reversed()
                findings.append(AdjustmentDiagnostic(.outcomeDescendant, member, path: graph.path(Array(path))))
            } else if fromMediator[i] != nil {
                let path = route(from: i, toward: fromMediator).reversed()
                findings.append(AdjustmentDiagnostic(.mediatorDescendant, member, path: graph.path(Array(path))))
            } else if fromTreatment[i] != nil {
                later.append(i)
            }
        }

        let toward = try routes(from: inputs, along: backDoor.parents).previous
        var open = try backDoor.openTrail(from: start, to: end, toward: toward)
        var collider: CausalPath?
        if let nodes = open {
            let path = graph.path(nodes, toward: toward)
            if !path.colliders.isEmpty {
                collider = path
                open = try backDoor.openTrail(from: start, to: end, toward: toward, allowColliders: false)
            }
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
            let blockers = open.filter { $0 != start && $0 != end && !graph.variables[$0].isLatent && !forbidden($0) }
            findings.append(AdjustmentDiagnostic(.openBackDoor, graph.names(blockers), path: graph.path(open)))
        }
        if let collider {
            let roots = try collider.colliders.map(graph.index)
            let opened = try routes(from: roots, along: graph.links.children).previous
            let members = inputs.filter { opened[$0] != nil }
            findings.append(AdjustmentDiagnostic(.openedCollider, graph.names(members), path: collider))
        }
        for i in later where collider == nil || (inputs.count > 1 && !activators.contains(i)) {
            let path = route(from: i, toward: fromTreatment).reversed()
            findings.append(AdjustmentDiagnostic(.treatmentDescendant, graph.names([i]), path: graph.path(Array(path))))
        }
        return AdjustmentCheck(variables: names, diagnostics: findings)
    }

    // A collider needs two routes entering by different parents. Give each variable capacity
    // one so that the routes cannot overlap and turn a detour into a false explanation.
    private func colliderPaths(given inputs: [Int], findAll: Bool) throws -> (path: CausalPath?, activators: Set<Int>) {
        let links = graph.links
        let toward = try routes(from: inputs, along: links.parents).previous
        let source = 2 * graph.variables.count
        var witness: CausalPath?
        var active: [Int] = []
        for collider in graph.variables.indices {
            try Task.checkCancellation()
            guard collider != start, collider != end, toward[collider] != nil,
                links.parents[collider].lazy.filter({ toward[$0] != $0 }).prefix(2).count == 2
            else { continue }

            var flow = FlowNetwork(count: source + 1, sink: 2 * collider)
            flow.connect(source, 2 * start)
            flow.connect(source, 2 * end)
            for i in graph.variables.indices {
                try Task.checkCancellation()
                flow.connect(2 * i, 2 * i + 1)
                for parent in links.parents[i] where parent != collider && toward[parent] != parent {
                    flow.connect(2 * i + 1, 2 * parent)
                    if toward[i] != nil { flow.connect(2 * parent + 1, 2 * i) }
                }
            }
            guard try flow.sendUnit(from: source), try flow.sendUnit(from: source) else { continue }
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
