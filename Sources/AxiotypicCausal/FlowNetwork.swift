// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

// Integral flow for two graph queries: minimum observed separators and disjoint routes into a collider.
// Edges come in pairs. Sending a unit forward permits a later search to send it back and reroute the flow.
struct FlowNetwork {
    private var edges: [[Int]]
    private var target: [Int] = []
    private var capacity: [Int] = []
    private var reached: [Bool]
    private var stops: [Bool]
    private var incoming: [Int]
    private var visited: [Int] = []

    init(count: Int, sink: Int) {
        edges = Array(repeating: [], count: count)
        reached = Array(repeating: false, count: count)
        stops = reached
        stops[sink] = true
        incoming = Array(repeating: -1, count: count)
    }

    mutating func connect(_ from: Int, _ to: Int, capacity amount: Int = 1) {
        edges[from].append(target.count)
        edges[to].append(target.count + 1)
        target.append(to)
        target.append(from)
        capacity.append(amount)
        capacity.append(0)
    }

    private mutating func expand(from start: Int) throws -> Int? {
        visited.removeAll(keepingCapacity: true)
        guard !reached[start] else { return nil }
        reached[start] = true
        visited.append(start)
        var head = 0
        while head < visited.count {
            try Task.checkCancellation()
            let node = visited[head]
            head += 1
            for edge in edges[node] where capacity[edge] > 0 {
                let next = target[edge]
                guard !reached[next] else { continue }
                reached[next] = true
                incoming[next] = edge
                visited.append(next)
                if stops[next] { return next }
            }
        }
        return nil
    }

    mutating func sendUnit(from source: Int) throws -> Bool {
        reached = Array(repeating: false, count: edges.count)
        guard var node = try expand(from: source) else { return false }
        while node != source {
            let edge = incoming[node]
            capacity[edge] -= 1
            capacity[edge ^ 1] += 1
            node = target[edge ^ 1]
        }
        return true
    }

    // After maximum flow, a minimum cut cannot cross a residual edge. Try to keep the entry
    // on the source side and the exit on the sink side, preserving all earlier choices.
    mutating func firstCut(from source: Int, eligible: [Bool]) throws -> [Int] {
        var size = 0
        while try sendUnit(from: source) { size += 1 }
        var result: [Int] = []
        for i in eligible.indices {
            if result.count == size { break }
            try Task.checkCancellation()
            let exit = 2 * i + 1
            guard eligible[i], !reached[exit] else { continue }
            stops[exit] = true
            if try expand(from: 2 * i) == nil {
                result.append(i)
            } else {
                stops[exit] = false
                for node in visited { reached[node] = false }
            }
        }
        return result
    }

    // Each variable in a disjoint route carries one unit, so there is just one successor.
    func route(from start: Int, to end: Int) -> [Int] {
        var path: [Int] = []
        var node = start
        while node != end {
            path.append(node)
            let exit = 2 * node + 1
            guard let edge = edges[exit].first(where: { $0.isMultiple(of: 2) && capacity[$0 ^ 1] > 0 }) else {
                preconditionFailure("Missing successor on a flow path")
            }
            node = target[edge] / 2
        }
        return path
    }
}
