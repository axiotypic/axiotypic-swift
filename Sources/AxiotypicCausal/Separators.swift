// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

// In the ancestors of the endpoints, connect each child and its parents as a family.
// A family has one extra node instead of a separate edge for every pair of parents.
// Cutting measured variables here blocks the corresponding paths in the original graph.
struct Separators {
    let first: Int
    let second: Int
    private let adjacent: [[Int]]
    private let eligible: [Bool]

    init(_ graph: CausalGraph, links: Links, first: Int, second: Int, forbidden: (Int) -> Bool = { _ in false }) throws
    {
        let count = graph.variables.count
        let ancestors = try routes(from: [first, second], along: links.parents).order
        var adjacent = [[Int]](repeating: [], count: 2 * count)
        var eligible = [Bool](repeating: false, count: count)
        for child in ancestors {
            try Task.checkCancellation()
            let family = count + child
            adjacent[family] = links.parents[child] + [child]
            for member in adjacent[family] {
                adjacent[member].append(family)
            }
            eligible[child] = child != first && child != second && !graph.variables[child].isLatent && !forbidden(child)
        }
        self.first = first
        self.second = second
        self.adjacent = adjacent
        self.eligible = eligible
    }

    private func reach(from start: Int, stoppingAt stop: [Bool]) throws -> [Bool] {
        var seen = [Bool](repeating: false, count: adjacent.count)
        seen[start] = true
        var queue = [start]
        var head = 0
        while head < queue.count {
            try Task.checkCancellation()
            for next in adjacent[queue[head]] where !seen[next] {
                seen[next] = true
                if next >= stop.count || !stop[next] { queue.append(next) }
            }
            head += 1
        }
        return seen
    }

    func exists() throws -> Bool {
        try !reach(from: first, stoppingAt: eligible)[second]
    }

    func firstMinimal() throws -> [Int]? {
        try closestCut(allowed: eligible, required: Array(repeating: false, count: eligible.count))
    }

    // Every path crosses the boundary. Its last boundary member is reachable from the
    // second endpoint without crossing any other member. These last members form a cut.
    // Each is necessary because the first endpoint can reach it without any other allowed node.
    private func closestCut(allowed: [Bool], required: [Bool]) throws -> [Int]? {
        var boundary = try reach(from: first, stoppingAt: allowed)
        guard !boundary[second] else { return nil }
        for i in boundary.indices {
            boundary[i] = i < allowed.count && boundary[i] && allowed[i]
        }
        let otherSide = try reach(from: second, stoppingAt: boundary)
        var cut: [Int] = []
        for i in allowed.indices {
            if boundary[i] && otherSide[i] {
                cut.append(i)
            } else if required[i] {
                // A required node stays on the boundary as we exclude choices. If every path
                // from it to the second endpoint crosses another boundary node, the first
                // endpoint can reach that other node directly, bypassing the required one.
                // No minimal cut in this branch can therefore require this node.
                return nil
            }
        }
        return cut
    }

    // Branch only on members of the last minimal cut, never on all subsets of the graph.
    // Requiring the earlier members makes each branch disjoint. Look one result ahead
    // to distinguish an exact fit from a truncated list.
    func minimal(limit: Int) throws -> (sets: [[Int]], complete: Bool) {
        if limit == 0 { return ([], try !exists()) }
        var allowed = eligible
        var required = [Bool](repeating: false, count: eligible.count)
        var decisions: [Int] = []
        var sets: [[Int]] = []
        while true {
            try Task.checkCancellation()
            if let cut = try closestCut(allowed: allowed, required: required) {
                if sets.count == limit { return (sets, false) }
                sets.append(cut)
                for member in cut where !required[member] {
                    required[member] = true
                    decisions.append(member)
                }
            }
            while let last = decisions.last, !required[last] {
                allowed[last] = true
                decisions.removeLast()
            }
            guard let next = decisions.last else { return (sets, true) }
            required[next] = false
            allowed[next] = false
        }
    }

    // Split each variable into entry and exit. Only the edges through eligible
    // variables cost one. Any other edge costs more than every possible measured cut.
    func smallest() throws -> [Int] {
        let count = eligible.count
        var network = FlowNetwork(count: 3 * count, sink: 2 * second)
        for i in eligible.indices where !adjacent[i].isEmpty {
            try Task.checkCancellation()
            let entry = 2 * i
            let exit = entry + 1
            network.connect(entry, exit, capacity: eligible[i] ? 1 : count)
            for family in adjacent[i] {
                network.connect(exit, count + family, capacity: count)
                network.connect(count + family, entry, capacity: count)
            }
        }
        return try network.firstCut(from: 2 * first + 1, eligible: eligible)
    }
}
