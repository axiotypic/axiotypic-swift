// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

/// A prediction of conditional independence between two measured variables.
public struct IndependenceStatement: Equatable, Sendable {
    /// The earlier endpoint in declaration order.
    public let first: String
    /// The other endpoint.
    public let second: String
    /// A smallest set of measured variables to hold fixed.
    ///
    /// An empty set means independence without adjustment.
    public let given: [String]
}

/// A bounded list of the independences implied by a graph.
public struct IndependenceReport: Sendable {
    /// At most one statement per measured pair, in declaration order.
    public let statements: [IndependenceStatement]
    /// Whether the list contains every pair that can be separated by measured variables.
    public let isComplete: Bool
}

extension CausalGraph {
    /// Lists measured pairs that the graph predicts are independent, possibly after conditioning.
    ///
    /// Each statement uses the fewest measured variables possible. Ties favor the set with the
    /// earliest differing member in declaration order. A zero limit only checks for omissions.
    /// A negative limit throws. The search checks for task cancellation.
    public func independencies(limit: Int) throws -> IndependenceReport {
        guard limit >= 0 else { throw CausalGraphError.negativeLimit }
        try Task.checkCancellation()
        let measured = variables.indices.filter { !variables[$0].isLatent }
        var statements: [IndependenceStatement] = []
        for (index, first) in measured.dropLast().enumerated() {
            // A path through unmeasured noncolliders alone cannot be blocked by measured inputs.
            let joined = try inseparable(from: first)
            var connected: Set<Int>?
            for second in measured[(index + 1)...] {
                try Task.checkCancellation()
                guard !joined.contains(second) else { continue }
                if connected == nil {
                    let ancestors = try routes(from: [first], along: links.parents).order
                    connected = try Set(routes(from: ancestors, along: links.children).order)
                }
                var search: Separators?
                if connected?.contains(second) == true {
                    let pair = try Separators(self, links: links, first: first, second: second)
                    guard try pair.exists() else { continue }
                    search = pair
                }
                if statements.count == limit {
                    return IndependenceReport(statements: statements, isComplete: false)
                }
                let given = try search?.smallest() ?? []
                statements.append(
                    IndependenceStatement(
                        first: variables[first].name, second: variables[second].name, given: names(given)))
            }
        }
        try Task.checkCancellation()
        return IndependenceReport(statements: statements, isComplete: true)
    }

    private func inseparable(from start: Int) throws -> Set<Int> {
        var seen: Set<Int> = [start]
        var queue = [start]
        // Go upstream through latent variables first, then downstream from all of them.
        for neighbors in [links.parents, links.children] {
            var head = 0
            while head < queue.count {
                try Task.checkCancellation()
                for next in neighbors[queue[head]] where seen.insert(next).inserted && variables[next].isLatent {
                    queue.append(next)
                }
                head += 1
            }
        }
        return seen
    }
}
