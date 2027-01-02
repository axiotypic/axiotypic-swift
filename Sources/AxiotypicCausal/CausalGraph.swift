// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

/// A variable identified by its name within a graph.
public struct CausalVariable: Hashable, Sendable {
    /// The name used in arrows, questions and results.
    public let name: String
    /// Whether the variable is unmeasured and unavailable for adjustment.
    public let isLatent: Bool

    /// Declares a measured variable by default.
    public init(_ name: String, isLatent: Bool = false) {
        self.name = name
        self.isLatent = isLatent
    }
}

/// A direct causal relationship in the proposed graph.
public struct CausalArrow: Hashable, Sendable {
    /// The name of the cause.
    public let from: String
    /// The name of the effect.
    public let to: String

    /// Draws an arrow from a cause to its effect.
    public init(_ from: String, _ to: String) {
        self.from = from
        self.to = to
    }
}

/// An invalid graph or query.
///
/// Positions start at zero in the input arrays.
public enum CausalGraphError: Error, Equatable {
    /// A variable name is empty or contains only whitespace.
    case emptyName(at: Int)
    /// Two variables have the same name.
    case duplicateVariable(at: Int)
    /// An arrow refers to an undeclared variable.
    case unknownEndpoint(at: Int)
    /// An arrow repeats an earlier arrow in the same direction.
    case duplicateArrow(at: Int)
    /// The arrows form a directed cycle, including an arrow back to its own source.
    case cycle
    /// A query names a variable outside this graph.
    case unknownVariable
    /// The query needs two distinct endpoints.
    case sameEndpoint
    /// A conditioning or adjustment set contains an endpoint.
    case conditionedEndpoint
    /// A path must join distinct variables by arrows and visit each variable at most once.
    case invalidPath
    /// A result limit cannot be negative.
    case negativeLimit
}

/// A directed acyclic graph of measured and unmeasured variables.
///
/// Names use Swift string equality. They are case sensitive, and canonically equivalent spellings
/// identify the same variable. Declare each variable once. An arrow points from cause to effect.
public struct CausalGraph: Sendable {
    /// The variables in declaration order.
    public let variables: [CausalVariable]
    /// The arrows in declaration order.
    public let arrows: [CausalArrow]
    /// Each cause precedes its effects.
    ///
    /// Roots enter the queue in variable order and children in arrow order.
    public let topologicalOrder: [String]

    private let indices: [String: Int]
    let links: Links

    /// Builds the graph, rejecting duplicate names, unknown endpoints, duplicate arrows and cycles.
    public init(variables: [CausalVariable], arrows: [CausalArrow]) throws {
        var indices: [String: Int] = [:]
        for (i, variable) in variables.enumerated() {
            try Task.checkCancellation()
            guard variable.name.unicodeScalars.contains(where: { !$0.properties.isWhitespace }) else {
                throw CausalGraphError.emptyName(at: i)
            }
            guard indices.updateValue(i, forKey: variable.name) == nil else {
                throw CausalGraphError.duplicateVariable(at: i)
            }
        }
        var links = Links(count: variables.count)
        var seen: Set<CausalArrow> = []
        for (i, arrow) in arrows.enumerated() {
            try Task.checkCancellation()
            guard let from = indices[arrow.from], let to = indices[arrow.to] else {
                throw CausalGraphError.unknownEndpoint(at: i)
            }
            guard seen.insert(arrow).inserted else { throw CausalGraphError.duplicateArrow(at: i) }
            links.parents[to].append(from)
            links.children[from].append(to)
        }

        let order = try links.topologicalSort().order
        guard order.count == variables.count else { throw CausalGraphError.cycle }
        self.variables = variables
        self.arrows = arrows
        self.indices = indices
        self.links = links
        self.topologicalOrder = order.map { variables[$0].name }
    }

    /// Returns direct causes of a variable in arrow order.
    public func parents(of name: String) throws -> [String] {
        try names(links.parents[index(name)])
    }

    /// Returns direct effects of a variable in arrow order.
    public func children(of name: String) throws -> [String] {
        try names(links.children[index(name)])
    }

    /// Returns all upstream variables in breadth-first order, excluding the starting variable.
    public func ancestors(of name: String) throws -> [String] {
        try names(routes(from: [index(name)], along: links.parents).order.dropFirst())
    }

    /// Returns all downstream variables in breadth-first order, excluding the starting variable.
    public func descendants(of name: String) throws -> [String] {
        try names(routes(from: [index(name)], along: links.children).order.dropFirst())
    }

    /// Tests for a directed path between two distinct variables.
    public func canReach(from first: String, to second: String) throws -> Bool {
        let (start, end) = try endpoints(first, second)
        return try routes(from: [start], along: links.children).previous[end] != nil
    }

    func index(_ name: String) throws -> Int {
        guard let i = indices[name] else { throw CausalGraphError.unknownVariable }
        return i
    }

    func names(_ members: some Sequence<Int>) -> [String] {
        members.map { variables[$0].name }
    }

    func endpoints(_ first: String, _ second: String) throws -> (Int, Int) {
        let start = try index(first)
        let end = try index(second)
        guard start != end else { throw CausalGraphError.sameEndpoint }
        return (start, end)
    }

    func conditioning(_ names: [String], excluding first: Int, _ second: Int) throws -> [Int] {
        var included: Set<Int> = []
        var inputs: [Int] = []
        for name in names {
            try Task.checkCancellation()
            let i = try index(name)
            guard i != first && i != second else { throw CausalGraphError.conditionedEndpoint }
            if included.insert(i).inserted { inputs.append(i) }
        }
        return inputs
    }
}

struct Links: Sendable {
    var parents: [[Int]]
    var children: [[Int]]

    init(count: Int) {
        parents = Array(repeating: [], count: count)
        children = parents
    }

    // Remove roots in declaration order. Only cycles and their descendants retain incoming arrows.
    func topologicalSort() throws -> (order: [Int], remaining: [Int]) {
        var incoming = parents.map(\.count)
        var order = parents.indices.filter { incoming[$0] == 0 }
        var head = 0
        while head < order.count {
            try Task.checkCancellation()
            for child in children[order[head]] {
                incoming[child] -= 1
                if incoming[child] == 0 { order.append(child) }
            }
            head += 1
        }
        return (order, incoming)
    }
}

// Each root points to itself. Following previous from a reachable variable gives a shortest route to a root.
func routes(from roots: [Int], along neighbors: [[Int]]) throws -> (order: [Int], previous: [Int?]) {
    try Task.checkCancellation()
    var previous = [Int?](repeating: nil, count: neighbors.count)
    var queue = roots
    for root in roots { previous[root] = root }
    var head = 0
    while head < queue.count {
        try Task.checkCancellation()
        let current = queue[head]
        head += 1
        for next in neighbors[current] where previous[next] == nil {
            previous[next] = current
            queue.append(next)
        }
    }
    return (queue, previous)
}

func route(from start: Int, toward previous: [Int?]) -> [Int] {
    var path = [start]
    var node = start
    while let next = previous[node], next != node {
        path.append(next)
        node = next
    }
    return path
}
