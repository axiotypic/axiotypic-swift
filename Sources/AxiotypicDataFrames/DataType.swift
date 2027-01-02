/// The type of the values in a series.
///
/// The raw value is its name in the JSON.
public enum DataType: String, CaseIterable, Hashable, Sendable {
    /// A binary floating-point number with 64, 32 or 16 bits.
    case float64, float32, float16
    /// A signed or unsigned integer with the given number of bits.
    case int64, uint64, int32, uint32, int16, uint16, int8, uint8
    /// A decimal with a 96-bit significand and up to 28 decimal places.
    case decimal
    /// An instant in milliseconds since 1970-01-01 at midnight UTC.
    case datetime64
    /// A date and time that can have an offset.
    case datetime
    /// A date and time with an offset.
    case datetimeoffset
    /// A calendar date without a time of day.
    case date
    /// A Boolean value.
    case bool
    /// One UTF-16 code unit.
    case char
    /// Text of any length.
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
