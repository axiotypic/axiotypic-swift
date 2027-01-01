/// The values of a series together with their form in JSON, so that one method can work with every type.
protocol ColumnProtocol {
    var type: DataType { get }
    var count: Int { get }
    var doubles: [Double?]? { get }
    /// A key for each value, which is `nil` for a missing one.
    ///
    /// See `Cell.key`.
    var keys: [AnyHashable?] { get }

    /// The position of the first value that the type can't hold.
    func firstInvalid(allowsMissing: Bool) -> Int?
    /// Writes the values as an array or, with labels, as an object.
    func encode(to container: inout KeyedEncodingContainer<FieldName>, labels: [String]?, allowsMissing: Bool) throws
}

struct Column<C: Cell>: ColumnProtocol {
    let type: DataType
    let values: [C.Value?]

    init(_ type: DataType, _ values: [C.Value?]) {
        self.type = type
        self.values = values
    }

    var count: Int { values.count }

    var doubles: [Double?]? {
        switch type {
        case .datetime64, .datetime, .datetimeoffset, .date, .bool, .char, .string: nil
        default: values.map { $0.flatMap(C.double) }
        }
    }

    var keys: [AnyHashable?] { values.map { $0.flatMap(C.key) } }

    func firstInvalid(allowsMissing: Bool) -> Int? {
        values.firstIndex { value in
            guard let value else { return !allowsMissing }
            return !C.isValid(value) || (allowsMissing && value == C.reserved)
        }
    }

    func encode(to container: inout KeyedEncodingContainer<FieldName>, labels: [String]?, allowsMissing: Bool) throws {
        // A value that is not a number is also a missing one, in a series that can have those.
        let cells = values.map { C(allowsMissing && $0.flatMap(C.key) == nil ? nil : $0) }
        if let labels {
            try container.encode(Dictionary(zip(labels, cells)) { first, _ in first }, forKey: "v")
        } else {
            try container.encode(cells, forKey: "v")
        }
    }
}

/// The values under `v` in the JSON, which are an array or, for labels, an object.
struct CellSource {
    let container: KeyedDecodingContainer<FieldName>
    let allowsMissing: Bool
    let isObject: Bool
    private(set) var labels: [String] = []

    mutating func read<C: Cell>(_: C.Type) throws -> [C.Value?] {
        func value(of cell: C) -> C.Value? {
            cell.value.flatMap { allowsMissing && C.key($0) == nil ? nil : $0 }
        }

        if isObject {
            // The original error has the label in its path, and a label can be personal.
            guard let labeled = try? container.decode([String: C].self, forKey: "v") else {
                throw container.invalid("The value of a label is not valid for the type.", forKey: "v")
            }
            // A decoder can rename property keys. Keep each label with its value from the same dictionary.
            let pairs = labeled.sorted { $0.key < $1.key }
            labels = pairs.map(\.key)
            return pairs.map { value(of: $0.value) }
        }
        return try container.decode([C].self, forKey: "v").map(value)
    }
}

/// The name of a property in the JSON.
struct FieldName: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) { self.stringValue = stringValue }
    init(stringLiteral value: String) { stringValue = value }
    init?(intValue: Int) { nil }
}
