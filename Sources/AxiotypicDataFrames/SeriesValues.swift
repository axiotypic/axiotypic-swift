public import AxiotypicValues
public import Foundation

/// The values of a series, in an array of their Swift type.
///
/// A missing value is `nil`. In a series that allows missing values, .NET reserves the largest value
/// of each integer type and the last millisecond of year 9999 in `datetime64`.
public enum SeriesValues: Hashable, Sendable {
    /// Double-precision floating-point numbers.
    case float64([Double?])
    /// Single-precision floating-point numbers.
    case float32([Float?])
    /// Each value is rounded to a 16-bit number where it is written or read.
    ///
    /// Intel Macs have no such type.
    case float16([Float?])
    /// Signed 64-bit integers.
    case int64([Int64?])
    /// Unsigned 64-bit integers.
    case uint64([UInt64?])
    /// Signed 32-bit integers.
    case int32([Int32?])
    /// Unsigned 32-bit integers.
    case uint32([UInt32?])
    /// Signed 16-bit integers.
    case int16([Int16?])
    /// Unsigned 16-bit integers.
    case uint16([UInt16?])
    /// Signed 8-bit integers.
    case int8([Int8?])
    /// Unsigned 8-bit integers.
    case uint8([UInt8?])
    /// A `Decimal` does not keep trailing zeros, so 12.50 is written as 12.5.
    case decimal([Decimal?])
    /// Instants in milliseconds since 1970-01-01 at midnight UTC.
    case datetime64([Timestamp?])
    /// Dates and times with an optional offset from UTC.
    case datetime([DateTime?])
    /// Dates and times that each have an offset from UTC.
    case datetimeoffset([DateTime?])
    /// Calendar dates without a time of day.
    case date([CalendarDate?])
    /// Boolean values.
    case bool([Bool?])
    /// Characters that each fit in one UTF-16 code unit.
    case char([Character?])
    /// Text whose exact spelling matters for categories and labels.
    case string([String?])

    /// The number of values, with the missing ones.
    public var count: Int { column.count }

    /// The type that the JSON names.
    public var type: DataType { column.type }

    /// The values as numbers, or `nil` if the type is not numeric.
    ///
    /// Missing values and those that are not a number are `nil`. A large whole number or a decimal is rounded.
    public var doubles: [Double?]? { column.doubles }
}

extension SeriesValues {
    var column: any ColumnProtocol {
        switch self {
        case .float64(let values): Column<FloatingCell<Double>>(.float64, values)
        case .float32(let values): Column<FloatingCell<Float>>(.float32, values)
        case .float16(let values): Column<HalfCell>(.float16, values)
        case .int64(let values): Column<IntegerCell<Int64>>(.int64, values)
        case .uint64(let values): Column<IntegerCell<UInt64>>(.uint64, values)
        case .int32(let values): Column<IntegerCell<Int32>>(.int32, values)
        case .uint32(let values): Column<IntegerCell<UInt32>>(.uint32, values)
        case .int16(let values): Column<IntegerCell<Int16>>(.int16, values)
        case .uint16(let values): Column<IntegerCell<UInt16>>(.uint16, values)
        case .int8(let values): Column<IntegerCell<Int8>>(.int8, values)
        case .uint8(let values): Column<IntegerCell<UInt8>>(.uint8, values)
        case .decimal(let values): Column<DecimalCell>(.decimal, values)
        case .datetime64(let values): Column<TimestampCell>(.datetime64, values)
        case .datetime(let values): Column<DateTimeCell>(.datetime, values)
        case .datetimeoffset(let values): Column<DateTimeOffsetCell>(.datetimeoffset, values)
        case .date(let values): Column<PlainCell<CalendarDate>>(.date, values)
        case .bool(let values): Column<PlainCell<Bool>>(.bool, values)
        case .char(let values): Column<CharacterCell>(.char, values)
        case .string(let values): Column<StringCell>(.string, values)
        }
    }

    init(_ type: DataType, from source: inout CellSource) throws {
        switch type {
        case .float64: self = .float64(try source.read(FloatingCell<Double>.self))
        case .float32: self = .float32(try source.read(FloatingCell<Float>.self))
        case .float16: self = .float16(try source.read(HalfCell.self))
        case .int64: self = .int64(try source.read(IntegerCell<Int64>.self))
        case .uint64: self = .uint64(try source.read(IntegerCell<UInt64>.self))
        case .int32: self = .int32(try source.read(IntegerCell<Int32>.self))
        case .uint32: self = .uint32(try source.read(IntegerCell<UInt32>.self))
        case .int16: self = .int16(try source.read(IntegerCell<Int16>.self))
        case .uint16: self = .uint16(try source.read(IntegerCell<UInt16>.self))
        case .int8: self = .int8(try source.read(IntegerCell<Int8>.self))
        case .uint8: self = .uint8(try source.read(IntegerCell<UInt8>.self))
        case .decimal: self = .decimal(try source.read(DecimalCell.self))
        case .datetime64: self = .datetime64(try source.read(TimestampCell.self))
        case .datetime: self = .datetime(try source.read(DateTimeCell.self))
        case .datetimeoffset: self = .datetimeoffset(try source.read(DateTimeOffsetCell.self))
        case .date: self = .date(try source.read(PlainCell<CalendarDate>.self))
        case .bool: self = .bool(try source.read(PlainCell<Bool>.self))
        case .char: self = .char(try source.read(CharacterCell.self))
        case .string: self = .string(try source.read(StringCell.self))
        }
    }
}
