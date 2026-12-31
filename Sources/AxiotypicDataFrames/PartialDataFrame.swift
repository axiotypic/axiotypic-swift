public import Foundation

/// A data frame that leaves out the columns whose type this version does not know.
///
/// A later version of the format can add a type. ``DataFrame`` then refuses the whole frame, so that a column can't
/// disappear without anyone noticing. Use this type instead if an app can show the rest of the frame. Check
/// ``DataFrame/unsupportedColumns`` to see what is missing.
///
/// It reads and writes the same JSON as `DataFrame`, so it can take its place as a property of your own types.
public struct PartialDataFrame: Hashable, Sendable {
    /// The columns that could be read, with the name and type of each one that was left out.
    public let frame: DataFrame

    /// Creates a partial data frame from one that you have, such as to send it.
    public init(_ frame: DataFrame) {
        self.frame = frame
    }

    /// Reads a data frame from JSON, without the columns whose type this version does not know.
    ///
    /// It throws for any other problem, as ``DataFrame/init(json:)`` does.
    public init(json: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: json)
    }
}

extension PartialDataFrame: Codable {
    /// Reads a data frame from the JSON format of Axiotypic, without the columns whose type this version does not know.
    ///
    /// The errors do not contain values, which can be personal.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(allowing: ["name", "col"])
        let columns = container.contains("col") ? try container.decode([AnyColumn].self, forKey: "col") : []
        let name = try container.decodeIfPresent(String.self, forKey: "name")
        do throws(DataFrameError) {
            guard columns.allSatisfy({ $0.count == columns.first?.count }) else {
                throw DataFrameError("The columns have different lengths.")
            }
            frame = try DataFrame(
                name: name,
                columns: columns.compactMap(\.series),
                unsupportedColumns: columns.compactMap(\.unsupported)
            )
        } catch {
            throw decoder.invalid(error)
        }
    }

    /// Writes the data frame in the JSON format of Axiotypic.
    ///
    /// It throws if columns were left out, as ``DataFrame/encode(to:)`` does.
    public func encode(to encoder: any Encoder) throws {
        try frame.encode(to: encoder)
    }
}

/// A column of any type.
private struct AnyColumn: Decodable {
    let count: Int
    var series: Series?
    var unsupported: UnsupportedColumn?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: FieldName.self)
        let type = try container.nestedContainer(keyedBy: FieldName.self, forKey: "vec").decode(
            String.self, forKey: "d")
        guard DataType.parse(type) == nil else {
            let series = try Series(from: decoder)
            self.series = series
            count = series.count
            return
        }

        // The format has rules that are the same for every type, so a column that breaks one is still an error.
        try container.check(allowing: ["name", "cat", "lbl", "vec"])
        count = try container.checkPart("vec", allowing: ["d", "l", "v"], ofType: type)
        if try container.hasValue(forKey: "cat") {
            _ = try container.checkPart("cat", allowing: ["d", "l", "ord", "v"], ofType: type)
        }
        if try container.hasValue(forKey: "lbl") {
            _ = try container.checkPart("lbl", allowing: ["d", "l", "v"], ofType: type)
        }
        unsupported = UnsupportedColumn(name: try container.decodeIfPresent(String.self, forKey: "name"), type: type)
    }
}

extension KeyedDecodingContainer<FieldName> {
    /// Checks a part of a column whose type is unknown, and returns the number of values.
    fileprivate func checkPart(_ key: FieldName, allowing names: Set<String>, ofType type: String) throws -> Int {
        let part = try nestedContainer(keyedBy: FieldName.self, forKey: key)
        try part.check(allowing: names)
        guard try part.decode(String.self, forKey: "d").lowercased() == type.lowercased() else {
            throw part.invalid("The type must be that of the series.", forKey: "d")
        }
        if part.contains("ord") { _ = try part.decode(Bool.self, forKey: "ord") }

        let isLabels = key.stringValue == "lbl"
        let length = isLabels || part.contains("l") ? try part.decode(Int.self, forKey: "l") : nil
        let count: Int?
        if !isLabels {
            count = try? part.decode([Scalar].self, forKey: "v").count
        } else if length == 0, !part.contains("v") {
            count = 0
        } else {
            count = try? part.decode([String: Scalar].self, forKey: "v").count
        }
        // The error of the decoder can contain a label.
        guard let count else { throw part.invalid("The values are not valid for any type.", forKey: "v") }
        guard length == nil || length == count else {
            throw part.invalid("The length must be the number of values.", forKey: "l")
        }
        guard count <= Series.maximumCount else {
            throw part.invalid("There are too many values.", forKey: "v")
        }
        return count
    }
}

/// A value of an unknown type, which can be anything but an array or an object.
private struct Scalar: Decodable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard
            container.decodeNil() || (try? container.decode(String.self)) != nil
                || (try? container.decode(Double.self)) != nil || (try? container.decode(Bool.self)) != nil
        else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "A value can't be an array or an object.")
        }
    }
}
