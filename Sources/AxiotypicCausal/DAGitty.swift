// Adapted from Axiotypic.Causal. Copyright (c) Indelvi Limited. MIT license.

/// A directed acyclic graph read from a DAGitty text file.
///
/// Variables appear in order of first mention. Arrows use indices so that two names with
/// different Unicode encodings stay distinct, even when Swift compares their strings as equal.
public struct DAGitty: Sendable {
    /// A variable's coordinates in the original drawing.
    public struct Position: Equatable, Sendable {
        /// The horizontal coordinate.
        public let x: Double
        /// The vertical coordinate.
        public let y: Double
    }

    /// A variable and the properties attached to it across all declarations.
    public struct Variable: Sendable {
        /// The original identifier, without quotes.
        public let name: String
        /// Whether the variable is unmeasured.
        public fileprivate(set) var isLatent = false
        /// Whether this variable is a proposed cause.
        public fileprivate(set) var isExposure = false
        /// Whether this variable is an outcome.
        public fileprivate(set) var isOutcome = false
        /// Whether the proposal adjusts for this variable.
        public fileprivate(set) var isAdjusted = false
        /// The last position given for this variable, if any.
        public fileprivate(set) var position: Position?
    }

    /// An arrow between two indices into the variables array.
    public struct Arrow: Hashable, Sendable {
        /// The index of the cause.
        public let from: Int
        /// The index of the effect.
        public let to: Int
    }

    /// Variables in declaration order.
    public let variables: [Variable]
    /// Directed arrows after expanding groups and chains.
    public let arrows: [Arrow]

    /// Reads one DAGitty `dag` block, including grouped endpoints and reversed arrows.
    ///
    /// The reader accepts up to 1,000,000 UTF-16 code units, 10,000 variables, 100,000
    /// arrows and 64 nested groups. It checks but discards bounding boxes and arrow positions.
    /// Invalid input throws a ``DAGittyError``.
    public static func read(_ text: String) throws -> DAGitty {
        try Reader(text).read()
    }
}

/// A problem in a DAGitty document, without the contents of the file.
public struct DAGittyError: Error, Equatable {
    /// The kind of problem.
    public enum Kind: Sendable {
        /// Missing or unsupported syntax, property or variable name.
        case syntax
        /// The document exceeds a size or nesting limit.
        case limit
        /// Only directed arrows are supported.
        case unsupportedArrow
        /// The same arrow appears twice.
        case repeatedArrow
        /// An arrow points to its source.
        case selfArrow
        /// The arrows form a directed cycle.
        case cycle
    }

    /// The rule that the input broke.
    public let kind: Kind
    /// The line, starting at one.
    public let line: Int
    /// The column in UTF-16 code units, starting at one.
    public let column: Int
}

private final class Reader {
    private struct Location {
        let line: Int
        let column: Int

        func error(_ kind: DAGittyError.Kind = .syntax) -> DAGittyError {
            DAGittyError(kind: kind, line: line, column: column)
        }
    }

    private let text: [UInt16]
    private var offset = 0
    private var line = 1
    private var lineStart = 0
    private var here: Location { Location(line: line, column: offset - lineStart + 1) }
    private var current: UInt16 { offset < text.count ? text[offset] : 0 }
    private var indices: [[UInt16]: Int] = [:]
    private var variables: [DAGitty.Variable] = []
    private var arrows: [DAGitty.Arrow] = []
    private var locations: [DAGitty.Arrow: Location] = [:]

    init(_ input: String) {
        text = Array(input.utf16.prefix(1_000_001))
    }

    func read() throws -> DAGitty {
        if text.count > 1_000_000 {
            while offset < 1_000_000 { advance() }
            throw here.error(.limit)
        }
        skipSpace(inside: false)
        guard take("dag", inside: false), take("{") else { throw here.error() }
        _ = try group(depth: 0)
        guard offset == text.count else { throw here.error() }
        try checkCycles()
        return DAGitty(variables: variables, arrows: arrows)
    }

    // A nested group supplies every distinct variable inside it as an endpoint, in input order.
    private func group(depth: Int) throws -> [Int] {
        var members: [Int] = []
        var seen: Set<Int> = []
        var left: [Int]?
        var reverse = false
        var arrow = here
        var hasArrow = false
        while !starts("}") {
            try Task.checkCancellation()
            let endpoint: [Int]
            var variable: Int?
            if starts("{") {
                guard depth < 64 else { throw here.error(.limit) }
                _ = take("{")
                endpoint = try group(depth: depth + 1)
            } else {
                let start = here
                let name = try name()
                if starts("=") {
                    guard left == nil && name == "bb" else { throw start.error() }
                    _ = try coordinates(count: 4)
                    continue
                }
                let index = try declare(name, at: start)
                variable = index
                endpoint = [index]
            }
            if depth > 0 {
                for id in endpoint where seen.insert(id).inserted { members.append(id) }
            }
            let isEdge = left != nil
            if let previous = left {
                try connect(previous, endpoint, reverse: reverse, at: arrow)
                hasArrow = hasArrow || (!previous.isEmpty && !endpoint.isEmpty)
                left = nil
            } else {
                hasArrow = false
            }
            if starts("[") {
                guard isEdge || variable != nil else { throw here.error() }
                _ = take("[")
                try properties(of: isEdge ? nil : variable, hasArrow: hasArrow)
            } else if starts("<->") || starts("--") || starts("<-@") || starts("@") {
                throw here.error(.unsupportedArrow)
            } else {
                arrow = here
                reverse = take("<-")
                if reverse || take("->") { left = endpoint }
            }
        }
        guard left == nil else { throw here.error() }
        _ = take("}", inside: depth > 0)
        return members
    }

    private func declare(_ name: String, at start: Location) throws -> Int {
        let key = Array(name.utf16)
        if let index = indices[key] { return index }
        let reserved = [
            "graph", "node", "__proto__", "constructor", "hasOwnProperty", "isPrototypeOf",
            "propertyIsEnumerable", "toLocaleString", "toString", "valueOf", "__defineGetter__",
            "__defineSetter__", "__lookupGetter__", "__lookupSetter__",
        ]
        guard name.unicodeScalars.contains(where: { !$0.properties.isWhitespace }),
            key.last != 92, !reserved.contains(name), !key.contains(where: { [0x85, 0x2028, 0x2029].contains($0) })
        else { throw start.error() }
        guard variables.count < 10_000 else { throw start.error(.limit) }
        let index = variables.count
        indices[key] = index
        variables.append(DAGitty.Variable(name: name))
        return index
    }

    private func connect(_ left: [Int], _ right: [Int], reverse: Bool, at location: Location) throws {
        guard left.count * right.count <= 100_000 - arrows.count else { throw location.error(.limit) }
        for a in left {
            for b in right {
                guard a != b else { throw location.error(.selfArrow) }
                let arrow = DAGitty.Arrow(from: reverse ? b : a, to: reverse ? a : b)
                if let old = locations[arrow] {
                    throw later(old, location).error(.repeatedArrow)
                }
                arrows.append(arrow)
                locations[arrow] = location
            }
        }
    }

    private func later(_ a: Location, _ b: Location) -> Location {
        (a.line, a.column) > (b.line, b.column) ? a : b
    }

    // A back edge closes a cycle on the current stack. Report the last arrow in the source,
    // which can differ from the last edge visited when the input contains a group.
    private func checkCycles() throws {
        var links = Links(count: variables.count)
        for arrow in arrows {
            links.children[arrow.from].append(arrow.to)
            links.parents[arrow.to].append(arrow.from)
        }
        // Match .NET's choice of cycle by starting only at nodes left after topological sorting.
        let sorted = try links.topologicalSort()
        guard sorted.order.count != variables.count else { return }
        var remaining = sorted.remaining
        var active = [Int?](repeating: nil, count: variables.count)
        for root in variables.indices where remaining[root] != 0 {
            var stack = [(node: root, next: 0)]
            active[root] = 0
            while let (node, next) = stack.last {
                try Task.checkCancellation()
                guard next < links.children[node].count else {
                    remaining[node] = 0
                    stack.removeLast()
                    continue
                }
                stack[stack.count - 1].next += 1
                let child = links.children[node][next]
                guard remaining[child] != 0 else { continue }
                if let index = active[child] {
                    let cycle = stack[index...].map(\.node) + [child]
                    let last = zip(cycle, cycle.dropFirst()).compactMap { locations[.init(from: $0, to: $1)] }
                    throw last.reduce(Location(line: 1, column: 1), later).error(.cycle)
                }
                active[child] = stack.count
                stack.append((child, 0))
            }
        }
    }

    private func properties(of index: Int?, hasArrow: Bool) throws {
        while !take("]") {
            let start = here
            let property = try name()
            if property == "pos" {
                guard index != nil || hasArrow else { throw start.error() }
                let position = try coordinates(count: 2)
                if let index { variables[index].position = position }
            } else {
                guard let index else { throw start.error() }
                switch property {
                case "exposure", "e": variables[index].isExposure = true
                case "outcome", "o": variables[index].isOutcome = true
                case "adjusted": variables[index].isAdjusted = true
                case "latent": variables[index].isLatent = true
                default: throw start.error()
                }
            }
            _ = take(",")
        }
    }

    private func coordinates(count: Int) throws -> DAGitty.Position {
        guard take("=") else { throw here.error() }
        let start = here
        let fields = try quoted().split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == count else { throw start.error() }
        let values = try fields.map { field in
            let trimmed = field.drop(while: { $0 == " " }).reversed().drop(while: { $0 == " " })
            let number = String(trimmed.reversed())
            guard number.utf8.allSatisfy({ (48...57).contains($0) || $0 == 45 || $0 == 46 }),
                let value = Double(number), value.isFinite
            else { throw start.error() }
            return value
        }
        return DAGitty.Position(x: values[0], y: values[1])
    }

    private func name() throws -> String {
        if starts("\"") { return try quoted() }
        let start = offset
        if starts("-") { offset += 1 }
        let first = offset
        while isBare(current) { offset += 1 }
        guard offset > first else { throw Location(line: line, column: start - lineStart + 1).error() }
        let result = String(decoding: text[start..<offset], as: UTF16.self)
        skipSpace()
        return result
    }

    private func isBare(_ unit: UInt16) -> Bool {
        switch unit {
        case 48...57, 65...90, 97...122, 95, 46: true
        default: false
        }
    }

    private func quoted() throws -> String {
        guard starts("\"") else { throw here.error() }
        offset += 1
        var value: [UInt16] = []
        while offset < text.count && !starts("\"") {
            guard current >= 32 && current != 127 else { throw here.error() }
            if starts("\\\"") { offset += 1 }
            value.append(current)
            offset += 1
        }
        guard take("\"") else { throw here.error() }
        return String(decoding: value, as: UTF16.self)
    }

    private func starts(_ token: String) -> Bool {
        text[offset...].starts(with: token.utf16)
    }

    private func take(_ token: String, inside: Bool = true) -> Bool {
        guard starts(token) else { return false }
        offset += token.utf16.count
        skipSpace(inside: inside)
        return true
    }

    private func skipSpace(inside: Bool = true) {
        while current == 32 || current == 9 || current == 10 || current == 13 || (inside && current == 59) {
            advance()
        }
    }

    private func advance() {
        let unit = current
        offset += 1
        if unit == 10 || unit == 13 {
            if unit != 10 || offset < 2 || text[offset - 2] != 13 { line += 1 }
            lineStart = offset
        }
    }
}
