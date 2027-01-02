// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

/// A reason the proposed variables do not meet the front-door criterion.
public enum FrontDoorCode: Sendable {
    /// The treatment or outcome is unmeasured.
    case latentEndpoint
    /// A proposed member is unmeasured.
    case latentInput
    /// No directed path connects the treatment to the outcome.
    case noCausalPath
    /// A directed path reaches the outcome without passing through the set.
    case uninterceptedCausalPath
    /// A path entering the treatment remains open to a member of the set.
    case treatmentBackDoor
    /// A path entering the set remains open to the outcome when the treatment is held fixed.
    case outcomeBackDoor
}

/// One failed condition and an example path when the failure concerns a path.
public struct FrontDoorDiagnostic: Equatable, Sendable {
    /// The condition that failed.
    public let code: FrontDoorCode
    /// The endpoints or member involved.
    public let variables: [String]
    /// A path that violates the condition, with arrows in their original directions.
    public let path: CausalPath?
}

/// The result of checking a set of measured variables for front-door identification.
public struct FrontDoorCheck: Sendable {
    /// The proposed variables in declaration order, without duplicates.
    public let variables: [String]
    /// Reasons the set fails, including at most one path per failed path condition.
    public let diagnostics: [FrontDoorDiagnostic]
    /// Whether the set identifies the total effect under the graph's assumptions.
    public var isValid: Bool { diagnostics.isEmpty }
}

extension TotalEffectQuestion {
    /// Checks whether a measured set can identify the total effect through intermediate variables.
    ///
    /// The set must intercept every causal path. No open back-door path may connect the
    /// treatment to the set. Holding the treatment fixed must block all back-door paths
    /// from the set to the outcome. Unknown names and endpoints in the set throw.
    public func checkFrontDoor(_ variables: [String]) throws -> FrontDoorCheck {
        try Task.checkCancellation()
        let members = Set(try graph.conditioning(variables, excluding: start, end))
        return try checkFrontDoorMembers(graph.variables.indices.filter(members.contains))
    }

    private func checkFrontDoorMembers(_ members: [Int]) throws -> FrontDoorCheck {
        let names = graph.names(members)
        var failures: [FrontDoorDiagnostic] = []
        for i in [start, end] where graph.variables[i].isLatent {
            failures.append(.init(code: .latentEndpoint, variables: graph.names([i]), path: nil))
        }
        for i in members where graph.variables[i].isLatent {
            failures.append(.init(code: .latentInput, variables: graph.names([i]), path: nil))
        }
        if isSupported && !hasCausalPath {
            failures.append(.init(code: .noCausalPath, variables: [treatment, outcome], path: nil))
        }
        guard isSupported && hasCausalPath else { return FrontDoorCheck(variables: names, diagnostics: failures) }

        // Remove outgoing arrows of the whole set together. This both stops directed paths
        // at members and prevents those arrows from opening colliders in the last check.
        let included = Set(members)
        var cut = graph.links
        for i in members { cut.children[i] = [] }
        for i in cut.parents.indices {
            try Task.checkCancellation()
            cut.parents[i].removeAll(where: included.contains)
        }
        let forward = try routes(from: [start], along: cut.children).previous
        if forward[end] != nil {
            let nodes = Array(route(from: end, toward: forward).reversed())
            failures.append(
                .init(
                    code: .uninterceptedCausalPath, variables: [treatment, outcome],
                    path: graph.path(nodes, toward: forward)))
        }

        let (toTreatment, toCause) = try treatmentBackDoors()
        if let i = members.first(where: { toCause[$0] != nil }) {
            let branch = route(from: i, toward: toCause)
            let nodes = route(from: branch.last ?? i, toward: toTreatment).reversed() + branch.reversed().dropFirst()
            failures.append(
                .init(
                    code: .treatmentBackDoor, variables: graph.names([i]),
                    path: graph.path(Array(nodes), toward: toTreatment)))
        }

        let toward = try routes(from: [start], along: cut.parents).previous
        if let trail = try cut.openTrail(from: members, to: end, toward: toward) {
            let nodes = trail.nodes
            failures.append(
                .init(
                    code: .outcomeBackDoor, variables: graph.names(nodes.prefix(1)),
                    path: graph.path(nodes, toward: toward)))
        }
        return FrontDoorCheck(variables: names, diagnostics: failures)
    }

    // An unconditioned back door goes up to an ancestor of the treatment, then
    // down to a member without passing through the treatment again.
    private func treatmentBackDoors() throws -> (toTreatment: [Int?], toCause: [Int?]) {
        let ancestors = try routes(from: [start], along: graph.links.parents)
        var children = graph.links.children
        children[start] = []
        let roots = graph.variables.indices.filter { $0 != start && ancestors.previous[$0] != nil }
        return (ancestors.previous, try routes(from: roots, along: children).previous)
    }

    /// Finds a measured front-door set in linear time, or nil if none exists.
    ///
    /// The result follows declaration order and may contain dispensable variables.
    /// A nil result does not rule out identification by a different method.
    public func findFrontDoorSet() throws -> [String]? {
        try Task.checkCancellation()
        guard isSupported && hasCausalPath else { return nil }
        let (_, toCause) = try treatmentBackDoors()
        var allowed = graph.variables.indices.map {
            $0 != start && $0 != end && !graph.variables[$0].isLatent && toOutcome[$0] != nil && toCause[$0] == nil
        }

        // Work back from the outcome. A candidate parent cuts its outgoing arrows,
        // so defer visiting its parents. If a downward step later rules it out,
        // resume the deferred search. Each node is visited at most once each way.
        var upstream = [Bool](repeating: false, count: allowed.count)
        var downstream = upstream
        upstream[end] = true
        var queue = [(node: end, visitParents: true)]
        var head = 0
        while head < queue.count {
            try Task.checkCancellation()
            let (node, visitParents) = queue[head]
            head += 1
            if node == start { continue }
            if visitParents {
                for parent in graph.links.parents[node] where !upstream[parent] {
                    upstream[parent] = true
                    if !allowed[parent] { queue.append((parent, true)) }
                }
            }
            for child in graph.links.children[node] where !downstream[child] {
                downstream[child] = true
                queue.append((child, allowed[child] && upstream[child]))
                allowed[child] = false
            }
        }
        let check = try checkFrontDoorMembers(allowed.indices.filter { allowed[$0] })
        return check.isValid ? check.variables : nil
    }
}
