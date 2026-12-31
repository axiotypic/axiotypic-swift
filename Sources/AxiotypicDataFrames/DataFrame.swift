public import Foundation

/// A table of named columns.
///
/// A data frame that contains `NaN` is not equal to a copy that you write as JSON and read again, because `NaN` never
/// equals itself. To compare such frames, compare the JSON from ``json()``.
public struct DataFrame: Hashable, Sendable {
    /// The name of the table, if it has one.
    public let name: String?
    /// The columns, in order.
    public let columns: [Series]
    /// The columns in the JSON whose type this version does not know.
    ///
    /// The other columns can still be used.
    public let unsupportedColumns: [UnsupportedColumn]

    /// Creates a data frame.
    ///
    /// All the columns must have the same number of values.
    public init(name: String? = nil, columns: [Series]) throws(DataFrameError) {
        try self.init(name: name, columns: columns, unsupportedColumns: [])
    }

    private init(
        name: String?,
        columns: [Series],
        unsupportedColumns: [UnsupportedColumn]
    ) throws(DataFrameError) {
        guard columns.allSatisfy({ $0.count == columns.first?.count }) else {
            throw DataFrameError("The columns have different lengths.")
        }
        self.name = name
        self.columns = columns
        self.unsupportedColumns = unsupportedColumns
    }

    /// The number of values in each column.
    public var rowCount: Int { columns.first?.count ?? 0 }

    /// The first column with this name.
    ///
    /// The name must match exactly, as in .NET. Swift takes "é" and "e" with a combining accent to be equal, but they can be
    /// the names of two columns.
    public subscript(name: String) -> Series? {
        columns.first { $0.name.map { $0.utf8.elementsEqual(name.utf8) } ?? false }
    }
}

/// A column that could not be read, because this version does not know its type.
public struct UnsupportedColumn: Hashable, Sendable {
    /// The name of the column, if it has one.
    public let name: String?
    /// The name of the type in the JSON.
    public let type: String
}

extension DataFrame {
    /// Reads a data frame from JSON.
    public init(json: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: json)
    }

    /// Writes the data frame as JSON that .NET can read.
    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

extension DataFrame: Codable {
    /// Reads a data frame from the JSON format of Axiotypic.
    ///
    /// The errors do not contain values, which can be personal.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(allowing: ["name", "col"])
        var columns: [Series] = []
        var unsupportedColumns: [UnsupportedColumn] = []
        for column in container.contains("col") ? try container.decode([Column].self, forKey: "col") : [] {
            switch column {
            case .series(let series): columns.append(series)
            case .unsupported(let column): unsupportedColumns.append(column)
            }
        }

        let name = try container.decodeIfPresent(String.self, forKey: "name")
        do throws(DataFrameError) {
            try self.init(name: name, columns: columns, unsupportedColumns: unsupportedColumns)
        } catch {
            throw decoder.invalid(error)
        }
    }

    /// Writes the data frame in the JSON format of Axiotypic.
    ///
    /// It throws if there are unsupported columns, which would be lost. The error does not contain the data.
    ///
    /// .NET needs the type before the values, so set the `outputFormatting` of a `JSONEncoder` to `.sortedKeys`.
    /// ``json()`` does that.
    public func encode(to encoder: any Encoder) throws {
        guard unsupportedColumns.isEmpty else {
            let problem = "The data frame has columns that this version could not read."
            // The error keeps the value that it is given, so it gets the number of columns and not the data frame.
            throw EncodingError.invalidValue(
                unsupportedColumns.count, .init(codingPath: encoder.codingPath, debugDescription: problem))
        }
        var container = encoder.container(keyedBy: FieldName.self)
        try container.encodeIfPresent(name, forKey: "name")
        try container.encode(columns, forKey: "col")
    }

    private enum Column: Decodable {
        case series(Series)
        case unsupported(UnsupportedColumn)

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: FieldName.self)
            let vector = try container.nestedContainer(keyedBy: FieldName.self, forKey: "vec")
            let type = try vector.decode(String.self, forKey: "d")
            if DataType.parse(type) == nil {
                let name = try container.decodeIfPresent(String.self, forKey: "name")
                self = .unsupported(UnsupportedColumn(name: name, type: type))
            } else {
                self = .series(try Series(from: decoder))
            }
        }
    }
}
