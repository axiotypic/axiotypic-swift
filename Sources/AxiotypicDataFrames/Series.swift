/// One column of a data frame.
public struct Series: Hashable, Sendable {
    /// The most values, categories or labels that a series can have.
    public static let maximumCount = 1_048_576

    /// The name of the column, if it has one.
    public let name: String?
    /// The values, whose type is that of the series.
    public let values: SeriesValues
    /// Whether the type in the JSON allows missing values, as `na_int32` does and `int32` does not.
    public let allowsMissing: Bool
    /// The values that the series can take, if it is categorical.
    public let categories: Categories?
    /// Text to show in place of values, if there is any.
    public let labels: Labels?

    /// Creates a series and checks it by the rules of the format.
    ///
    /// Categories and labels use the type of `values`. If you supply categories, they must cover every value
    /// except missing values and `NaN`. The series omits empty categories and labels after these checks.
    public init(
        name: String? = nil,
        values: SeriesValues,
        allowsMissing: Bool = false,
        categories: Categories? = nil,
        labels: Labels? = nil
    ) throws(DataFrameError) {
        self.name = name
        self.values = values
        self.allowsMissing = allowsMissing
        self.categories = categories?.values.count == 0 ? nil : categories
        self.labels = labels?.isEmpty == true ? nil : labels

        try check(values, "value")
        if let categories {
            try check(categories.values, "category")
            try categories.check(values)
        }
        if let labels = self.labels {
            try check(labels.values, "label")
            try labels.check()
        }
    }

    /// The number of values, with the missing ones.
    public var count: Int { values.count }

    /// The label of each value, which is `nil` where a value has none.
    public var valueLabels: [String?] {
        guard let labels else { return Array(repeating: nil, count: count) }
        let names = Dictionary(zip(labels.values.column.keys, labels.names)) { first, _ in first }
        return values.column.keys.map { names[$0] }
    }

    private func check(_ part: SeriesValues, _ kind: String) throws(DataFrameError) {
        guard part.type == values.type else { throw DataFrameError("Each \(kind) must have the type of the series.") }
        guard part.count <= Self.maximumCount else { throw DataFrameError("There are too many of: \(kind).") }
        if let position = part.column.firstInvalid(allowsMissing: allowsMissing) {
            throw DataFrameError("The \(kind) at position \(position) is not valid for the type.")
        }
    }
}

/// The values that a series can take.
public struct Categories: Hashable, Sendable {
    /// The categories, each once.
    ///
    /// If they are ordered, they go from the lowest to the highest.
    public let values: SeriesValues
    /// Whether the order of the categories has a meaning.
    public let isOrdered: Bool

    /// Creates a set of categories.
    ///
    /// The series that takes it checks it.
    public init(_ values: SeriesValues, isOrdered: Bool = false) {
        self.values = values
        self.isOrdered = isOrdered
    }

    fileprivate func check(_ series: SeriesValues) throws(DataFrameError) {
        let keys = values.column.keys
        let distinct = Set(keys)
        guard distinct.count == keys.count else { throw DataFrameError("A category is repeated.") }
        guard !isOrdered || !distinct.contains(nil) else {
            throw DataFrameError("An ordered set of categories has no place for a missing value.")
        }
        if let position = series.column.keys.firstIndex(where: { $0 != nil && !distinct.contains($0) }) {
            throw DataFrameError("The value at position \(position) is not one of the categories.")
        }
    }
}

/// Text to show in place of values.
///
/// No two values share a label. Labels that Swift takes to be equal, such as "é" and "e" with a combining accent, count as
/// one, because `JSONEncoder` and `JSONDecoder` keep only one of them.
public struct Labels: Hashable, Sendable {
    /// The labels.
    ///
    /// Those that come from JSON are in alphabetical order.
    public let names: [String]
    /// The value that each label stands for, in the same order.
    public let values: SeriesValues

    /// Creates a set of labels, with one value for each.
    ///
    /// The series that takes it checks it.
    public init(_ names: [String], for values: SeriesValues) {
        self.names = names
        self.values = values
    }

    fileprivate var isEmpty: Bool { names.isEmpty && values.count == 0 }

    fileprivate func check() throws(DataFrameError) {
        let keys = values.column.keys
        guard names.count == keys.count else { throw DataFrameError("Each label must have one value.") }
        guard Set(names).count == names.count else { throw DataFrameError("A label is repeated.") }
        guard Set(keys).count == keys.count else { throw DataFrameError("Two labels have the same value.") }
    }
}

/// A series or data frame breaks a rule of the format.
///
/// The message does not contain a value, which can be personal.
public struct DataFrameError: Error, Hashable, Sendable, CustomStringConvertible {
    /// What is wrong, and where.
    public let description: String

    init(_ description: String) { self.description = description }
}
