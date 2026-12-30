/// The type of the values in a series.
///
/// The raw value is its name in the JSON.
public enum DataType: String, CaseIterable, Hashable, Sendable {
    case float64, float32, float16
    case int64, uint64, int32, uint32, int16, uint16, int8, uint8
    case decimal
    /// An instant in UTC, in milliseconds.
    case datetime64
    /// A date and time that can have an offset.
    case datetime
    /// A date and time with an offset.
    case datetimeoffset
    case date
    case bool
    /// One UTF-16 code unit.
    case char
    case string

    /// Reads a name from the JSON.
    ///
    /// The prefix `na_` marks a series that can have missing values.
    static func parse(_ name: String) -> (type: DataType, allowsMissing: Bool)? {
        let name = name.lowercased()
        let allowsMissing = name.hasPrefix("na_")
        return DataType(rawValue: allowsMissing ? String(name.dropFirst(3)) : name).map { ($0, allowsMissing) }
    }
}
