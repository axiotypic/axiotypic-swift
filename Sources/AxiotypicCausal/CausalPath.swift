// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

/// A route through the graph.
///
/// The route can follow arrows in either direction.
public struct CausalPath: Equatable, Sendable {
    /// Names from the start of the path to the end, including both endpoints.
    public let variables: [String]
    /// The corresponding arrows in path order, each pointing in its original direction.
    public let arrows: [CausalArrow]
    /// Variables where the arrows on both sides of the path point inward.
    public let colliders: [String]
    /// One shortest route from each collider to a variable held fixed, including both ends.
    ///
    /// A route contains just the collider when the collider itself is held fixed.
    public let openingRoutes: [String: [String]]
}

extension CausalGraph {
    /// Tests whether holding the given variables fixed blocks every path between the two endpoints.
    ///
    /// This is d-separation. The graph then predicts conditional independence.
    public func isDSeparated(_ first: String, _ second: String, given: [String] = []) throws -> Bool {
        try openTrail(from: first, to: second, given: given) == nil
    }

    /// Finds a shortest open path, or returns nil if the endpoints are d-separated.
    ///
    /// If several inputs are equally close to a collider, its route ends at the first such input in `given`.
    public func openPath(from first: String, to second: String, given: [String] = []) throws -> CausalPath? {
        try openTrail(from: first, to: second, given: given).map { path($0.nodes, toward: $0.toward) }
    }

    private func openTrail(from first: String, to second: String, given: [String]) throws -> OpenTrail? {
        let (start, end) = try endpoints(first, second)
        let inputs = try conditioning(given, excluding: start, end)
        let toward = try routes(from: inputs, along: links.parents).previous
        return try links.openTrail(from: start, to: end, toward: toward)
    }

    /// Tests a specific path of two or more distinct variables.
    ///
    /// At a collider, the path opens if the collider or a descendant is held fixed.
    /// At any other interior variable, holding it fixed blocks the path.
    public func isPathOpen(_ path: [String], given: [String] = []) throws -> Bool {
        let nodes = try path.map(index)
        guard nodes.count >= 2, Set(nodes).count == nodes.count else { throw CausalGraphError.invalidPath }
        let inputs = try conditioning(given, excluding: nodes[0], nodes[nodes.count - 1])
        let toward = try routes(from: inputs, along: links.parents).previous
        var open = true
        var enteredFromParent = false
        for (i, j) in zip(nodes, nodes.dropFirst()) {
            try Task.checkCancellation()
            let forward = links.parents[j].contains(i)
            guard forward || links.parents[i].contains(j) else { throw CausalGraphError.invalidPath }
            if enteredFromParent && !forward {
                if toward[i] == nil { open = false }
            } else if toward[i] == i {
                open = false
            }
            enteredFromParent = forward
        }
        return open
    }

    func path(_ nodes: [Int], toward: [Int?]) -> CausalPath {
        let ordered = names(nodes)
        var arrows: [CausalArrow] = []
        var colliders: [String] = []
        var openings: [String: [String]] = [:]
        for i in 1..<nodes.count {
            let a = ordered[i - 1]
            let b = ordered[i]
            if links.parents[nodes[i]].contains(nodes[i - 1]) {
                arrows.append(CausalArrow(a, b))
            } else {
                if arrows.last?.to == a {
                    colliders.append(a)
                    openings[a] = names(route(from: nodes[i - 1], toward: toward))
                }
                arrows.append(CausalArrow(b, a))
            }
        }
        return CausalPath(variables: ordered, arrows: arrows, colliders: colliders, openingRoutes: openings)
    }
}

// Trace the search only when the caller needs an explanation.
struct OpenTrail {
    let endState: Int
    let previous: [Int]
    let toward: [Int?]

    var nodes: [Int] {
        var state = endState
        var trail = [state / 2]
        while previous[state] != state {
            state = previous[state]
            trail.append(state / 2)
        }
        return trail.reversed()
    }
}

extension Links {
    // Two states per variable: arriving from a child (even), or from a parent (odd).
    // An arrival from a parent can leave by a parent only at an activated collider.
    func openTrail(from start: Int, to end: Int, toward: [Int?], allowColliders: Bool = true) throws -> OpenTrail? {
        try openTrail(from: [start], to: end, toward: toward, allowColliders: allowColliders)
    }

    func openTrail(from starts: [Int], to end: Int, toward: [Int?], allowColliders: Bool = true) throws -> OpenTrail? {
        var previous = [Int](repeating: -1, count: 2 * parents.count)
        var queue = starts.map { 2 * $0 }
        for state in queue { previous[state] = state }
        var head = 0
        while head < queue.count {
            try Task.checkCancellation()
            let state = queue[head]
            head += 1
            let node = state / 2
            if node == end {
                return OpenTrail(endState: state, previous: previous, toward: toward)
            }

            let fixed = toward[node] == node
            if state.isMultiple(of: 2) ? !fixed : allowColliders && toward[node] != nil {
                for parent in parents[node] where previous[2 * parent] == -1 {
                    previous[2 * parent] = state
                    queue.append(2 * parent)
                }
            }
            if !fixed {
                for child in children[node] where previous[2 * child + 1] == -1 {
                    previous[2 * child + 1] = state
                    queue.append(2 * child + 1)
                }
            }
        }
        return nil
    }
}
