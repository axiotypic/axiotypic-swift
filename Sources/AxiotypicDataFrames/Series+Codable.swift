extension Series: Codable {
    /// Reads a series from the JSON format of Axiotypic.
    ///
    /// The errors do not contain values, which can be personal.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(allowing: ["name", "cat", "lbl", "vec"])
        let vector = try Part(in: container, forKey: "vec", allowing: ["d", "l", "v"])

        var categories: Categories?
        if try container.hasValue(forKey: "cat") {
            let part = try Part(in: container, forKey: "cat", allowing: ["d", "l", "ord", "v"], matching: vector)
            categories = Categories(part.values, isOrdered: part.isOrdered)
        }

        var labels: Labels?
        if try container.hasValue(forKey: "lbl") {
            let part = try Part(in: container, forKey: "lbl", allowing: ["d", "l", "v"], matching: vector)
            labels = Labels(part.labels, for: part.values)
        }

        let name = try container.decodeIfPresent(String.self, forKey: "name")
        do throws(DataFrameError) {
            try self.init(
                name: name,
                values: vector.values,
                allowsMissing: vector.allowsMissing,
                categories: categories,
                labels: labels
            )
        } catch {
            throw decoder.invalid(error)
        }
    }

    /// Writes the series in the JSON format of Axiotypic.
    ///
    /// .NET needs the type before the values, so set the `outputFormatting` of a `JSONEncoder` to `.sortedKeys`.
    /// ``DataFrame/json()`` does that.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: FieldName.self)
        try container.encodeIfPresent(name, forKey: "name")

        func encode(
            _ values: SeriesValues, forKey key: FieldName, isOrdered: Bool = false, labels: [String]? = nil
        ) throws {
            var part = container.nestedContainer(keyedBy: FieldName.self, forKey: key)
            try part.encode((allowsMissing ? "na_" : "") + values.type.rawValue, forKey: "d")
            try part.encode(values.count, forKey: "l")
            if isOrdered { try part.encode(true, forKey: "ord") }
            try values.column.encode(to: &part, labels: labels, allowsMissing: allowsMissing)
        }

        if let categories { try encode(categories.values, forKey: "cat", isOrdered: categories.isOrdered) }
        if let labels { try encode(labels.values, forKey: "lbl", labels: labels.names) }
        try encode(values, forKey: "vec")
    }
}

/// A part of a series in the JSON: its values, its categories or its labels.
private struct Part {
    let values: SeriesValues
    let allowsMissing: Bool
    let isOrdered: Bool
    /// The names of the properties in `v`, if it is an object.
    let labels: [String]

    init(
        in series: KeyedDecodingContainer<FieldName>,
        forKey key: FieldName,
        allowing names: Set<String>,
        matching vector: Part? = nil
    ) throws {
        let container = try series.nestedContainer(keyedBy: FieldName.self, forKey: key)
        try container.check(allowing: names)

        let typeName = try container.decode(String.self, forKey: "d")
        guard let (type, allowsMissing) = DataType.parse(typeName) else {
            throw container.invalid("The type \(typeName) is not supported.", forKey: "d")
        }
        if let vector, vector.values.type != type || vector.allowsMissing != allowsMissing {
            throw container.invalid("The type must be that of the series.", forKey: "d")
        }

        let isLabels = key.stringValue == "lbl"
        let length = try container.length(required: isLabels)
        if isLabels, length == 0, !container.contains("v") {
            labels = []
            values = .string([])
        } else {
            var source = CellSource(container: container, allowsMissing: allowsMissing, isObject: isLabels)
            values = try SeriesValues(type, from: &source)
            labels = source.labels
        }
        guard length == nil || length == values.count else {
            throw container.invalid("The length must be the number of values.", forKey: "l")
        }

        self.allowsMissing = allowsMissing
        isOrdered = container.contains("ord") ? try container.decode(Bool.self, forKey: "ord") : false
    }
}

extension Decoder {
    /// Gets the object that this decoder is at, and refuses one with other properties than these.
    func container(allowing names: Set<String>) throws -> KeyedDecodingContainer<FieldName> {
        let container = try container(keyedBy: FieldName.self)
        try container.check(allowing: names)
        return container
    }

    func invalid(_ error: DataFrameError) -> DecodingError {
        .dataCorrupted(.init(codingPath: codingPath, debugDescription: error.description, underlyingError: error))
    }
}

extension KeyedDecodingContainer<FieldName> {
    /// Checks the declared length before reading the values, even for a column of an unknown type.
    func length(required: Bool) throws -> Int? {
        guard required || contains("l") else { return nil }
        guard let length = try decode(IntegerCell<Int>.self, forKey: "l").value,
            (0...Series.maximumCount).contains(length)
        else {
            throw invalid("The length must be between 0 and \(Series.maximumCount).", forKey: "l")
        }
        return length
    }

    func check(allowing names: Set<String>) throws {
        if let other = allKeys.first(where: { !names.contains($0.stringValue) }) {
            throw invalid("The format has no such property.", forKey: other)
        }
    }

    /// Whether the property is there and is not null.
    func hasValue(forKey key: FieldName) throws -> Bool {
        try contains(key) && !decodeNil(forKey: key)
    }

    func invalid(_ problem: String, forKey key: FieldName) -> DecodingError {
        .dataCorruptedError(forKey: key, in: self, debugDescription: problem)
    }
}
