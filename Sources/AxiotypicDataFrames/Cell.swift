import AxiotypicValues
import Foundation

/// The form in JSON of one value, which can be missing.
protocol Cell: Codable {
    associatedtype Value: Hashable, Sendable

    /// The largest value of the type, if .NET uses it to mark a missing one.
    ///
    /// A series with missing values can't hold it.
    static var reserved: Value? { get }

    var value: Value? { get }

    init(_ value: Value?)

    /// Whether the type can hold `value`, where the Swift type is wider.
    static func isValid(_ value: Value) -> Bool

    /// A key that is the same for equal values, such as one instant with two offsets.
    ///
    /// It is `nil` for one that is not a number.
    static func key(_ value: Value) -> AnyHashable?

    static func double(_ value: Value) -> Double?
}

extension Cell {
    static var reserved: Value? { nil }
    static func isValid(_ value: Value) -> Bool { true }
    static func key(_ value: Value) -> AnyHashable? { AnyHashable(value) }
    static func double(_ value: Value) -> Double? { nil }
}

/// The names that .NET accepts for a missing number.
private let missingNames: Set<String> = ["nan", "na", "null"]

extension Decoder {
    /// Reads one value with `read`, or a missing one as `nil`.
    ///
    /// The error does not contain the value, which can be personal and which the errors of `JSONDecoder` can quote.
    fileprivate func cell<Value>(
        _ read: (any SingleValueDecodingContainer) throws -> Value?
    ) throws -> Value? {
        let container = try singleValueContainer()
        if container.decodeNil() { return nil }
        guard let value = try? read(container) else { throw invalidValue }
        return value
    }

    /// Reads one number, which can also be a name such as `"NaN"`.
    fileprivate func numberCell<Value: Decodable>(
        named names: [String: Value] = [:],
        _ read: (any SingleValueDecodingContainer) throws -> Value?
    ) throws -> Value? {
        let container = try singleValueContainer()
        if container.decodeNil() { return nil }
        if let value = try? read(container) { return value }
        guard let name = try? container.decode(String.self).lowercased() else { throw invalidValue }
        if let value = names[name] { return value }
        guard missingNames.contains(name) else { throw invalidValue }
        return nil
    }

    fileprivate var invalidValue: DecodingError {
        .dataCorrupted(.init(codingPath: codingPath, debugDescription: "The value is not valid for the type."))
    }
}

extension SingleValueDecodingContainer {
    /// Reads zero even with an exponent outside the range of `Decimal`, such as 0e999999999.
    fileprivate func decimal() throws -> Decimal? {
        if let value = try? decode(Decimal.self) { return value }
        return try decode(Double.self) == 0 ? .zero : nil
    }

    /// Checks the decimal first because `JSONDecoder` can drop a fraction when it reads an integer.
    fileprivate func integer<Value: FixedWidthInteger & Decodable>(_ type: Value.Type) throws -> Value? {
        guard let number = try decimal(), number.isZero || number.exponent >= 0 else { return nil }
        if let value = try? decode(type) { return value }
        // JSONDecoder refuses some whole numbers at the ends of the range, such as 1.8446744073709551615e19 as a UInt64.
        return Value(number.description)
    }
}

extension Encoder {
    fileprivate func write(_ value: (some Encodable)?) throws {
        var container = singleValueContainer()
        if let value { try container.encode(value) } else { try container.encodeNil() }
    }

    /// Writes a number, or the name of one that JSON does not have.
    fileprivate func write(floating value: (some BinaryFloatingPoint & Encodable)?) throws {
        guard let value, !value.isFinite else { return try write(value) }
        try write(value.isNaN ? "NaN" : value < 0 ? "-Infinity" : "Infinity")
    }
}

struct PlainCell<Value: Codable & Hashable & Sendable>: Cell {
    let value: Value?

    init(_ value: Value?) { self.value = value }
    init(from decoder: any Decoder) throws { value = try decoder.cell { try $0.decode(Value.self) } }
    func encode(to encoder: any Encoder) throws { try encoder.write(value) }
}

struct FloatingCell<Value: BinaryFloatingPoint & Codable & Sendable>: Cell {
    let value: Value?

    init(_ value: Value?) { self.value = value }

    init(from decoder: any Decoder) throws {
        value = try decoder.numberCell(
            named: ["nan": .nan, "na": .nan, "infinity": .infinity, "-infinity": -.infinity]
        ) { try $0.decode(Value.self) }
    }

    func encode(to encoder: any Encoder) throws { try encoder.write(floating: value) }

    static func key(_ value: Value) -> AnyHashable? { value.isNaN ? nil : AnyHashable(value) }
    static func double(_ value: Value) -> Double? { value.isNaN ? nil : Double(value) }
}

struct HalfCell: Cell {
    let value: Float?

    init(_ value: Float?) { self.value = value.map { Self.rounded(Double($0)) } }

    init(from decoder: any Decoder) throws {
        value = try decoder.numberCell(
            named: ["nan": .nan, "na": .nan, "infinity": .infinity, "-infinity": -.infinity]
        ) { container in
            let value = Self.rounded(try container.decode(Double.self), decimal: try? container.decode(Decimal.self))
            return value.isFinite ? value : nil
        }
    }

    func encode(to encoder: any Encoder) throws { try encoder.write(floating: value) }

    static func isValid(_ value: Float) -> Bool { !value.isFinite || rounded(Double(value)).isFinite }
    static func key(_ value: Float) -> AnyHashable? { value.isNaN ? nil : AnyHashable(rounded(Double(value))) }
    static func double(_ value: Float) -> Double? { value.isNaN ? nil : Double(value) }

    /// Rounds to the 11 significant bits and the smallest exponent of a 16-bit number.
    ///
    /// A `Double` is already rounded, so it can be in the middle of two 16-bit numbers when the number in the JSON is not.
    /// `decimal` has more digits, and decides the direction then.
    private static func rounded(_ value: Double, decimal: @autoclosure () -> Decimal? = nil) -> Float {
        guard value.isFinite, value != 0 else { return Float(value) }
        let unit = Double(sign: .plus, exponent: max(Int(value.exponent) - 10, -24), significand: 1)
        let units = value / unit
        var rule = FloatingPointRoundingRule.toNearestOrEven
        if abs(units - units.rounded(.towardZero)) == 0.5, let decimal = decimal() {
            // The middle is a multiple of 2 to the power -25, which is 5 to the power 25 with 25 decimal places.
            let step = Decimal(sign: .plus, exponent: -25, significand: 298_023_223_876_953_125)
            let middle = Decimal(Int64(value * 0x1p25)) * step
            if decimal != middle { rule = decimal > middle ? .up : .down }
        }
        let rounded = units.rounded(rule) * unit
        return abs(rounded) > 65504 ? (value < 0 ? -.infinity : .infinity) : Float(rounded)
    }
}

struct IntegerCell<Value: FixedWidthInteger & Codable & Sendable>: Cell {
    static var reserved: Value? { Value.max }

    let value: Value?

    init(_ value: Value?) { self.value = value }

    init(from decoder: any Decoder) throws {
        value = try decoder.numberCell { try $0.integer(Value.self) }
    }

    func encode(to encoder: any Encoder) throws { try encoder.write(value) }

    static func double(_ value: Value) -> Double? { Double(value) }
}

struct TimestampCell: Cell {
    static var reserved: Timestamp? { Timestamp(millisecondsSince1970: 253_402_300_799_999) }

    let value: Timestamp?

    init(_ value: Timestamp?) { self.value = value }

    init(from decoder: any Decoder) throws {
        let milliseconds = try decoder.numberCell { try $0.integer(Int64.self) }
        value = try milliseconds.map {
            guard let value = Timestamp(millisecondsSince1970: $0) else { throw decoder.invalidValue }
            return value
        }
    }

    func encode(to encoder: any Encoder) throws { try encoder.write(value?.millisecondsSince1970) }
}

struct DecimalCell: Cell {
    /// The largest whole number that 96 bits hold, which .NET allows for the digits of a decimal.
    private static let maximum = Decimal(string: "79228162514264337593543950335") ?? .greatestFiniteMagnitude

    let value: Decimal?

    init(_ value: Decimal?) { self.value = value }

    init(from decoder: any Decoder) throws {
        value = try decoder.cell {
            guard let value = try $0.decimal(), Self.isValid(value) else { return nil }
            return value
        }
    }

    func encode(to encoder: any Encoder) throws { try encoder.write(value) }

    static func isValid(_ value: Decimal) -> Bool {
        guard value.isFinite, value.magnitude <= maximum else { return false }
        return value.isZero || (value.exponent >= -28 && value.significand.magnitude <= maximum)
    }

    static func double(_ value: Decimal) -> Double? { Double(value.description) }
}

struct DateTimeCell: Cell {
    let value: DateTime?

    init(_ value: DateTime?) { self.value = value }
    init(from decoder: any Decoder) throws { value = try decoder.cell { try $0.decode(DateTime.self) } }
    func encode(to encoder: any Encoder) throws { try encoder.write(value) }

    static func key(_ value: DateTime) -> AnyHashable? { AnyHashable(value.ticksSince1970) }
}

struct DateTimeOffsetCell: Cell {
    let value: DateTime?

    init(_ value: DateTime?) { self.value = value }

    init(from decoder: any Decoder) throws {
        value = try decoder.cell {
            // .NET takes a time without an offset to be in the time zone of the reader, so its value is not known.
            let value = try $0.decode(DateTime.self)
            return Self.isValid(value) ? value : nil
        }
    }

    func encode(to encoder: any Encoder) throws { try encoder.write(value?.descriptionWithNumericOffset) }

    static func isValid(_ value: DateTime) -> Bool { value.offsetMinutes != nil }
    static func key(_ value: DateTime) -> AnyHashable? { AnyHashable(value.ticksSince1970) }
}

struct CharacterCell: Cell {
    let value: Character?

    init(_ value: Character?) { self.value = value }

    init(from decoder: any Decoder) throws {
        value = try decoder.cell {
            let text = try $0.decode(String.self)
            return text.utf16.count == 1 ? text.first : nil
        }
    }

    func encode(to encoder: any Encoder) throws { try encoder.write(value.map { String($0) }) }

    static func isValid(_ value: Character) -> Bool { value.utf16.count == 1 }
    static func key(_ value: Character) -> AnyHashable? { AnyHashable(Array(value.utf8)) }
}

struct StringCell: Cell {
    let value: String?

    init(_ value: String?) { self.value = value }
    init(from decoder: any Decoder) throws { value = try decoder.cell { try $0.decode(String.self) } }
    func encode(to encoder: any Encoder) throws { try encoder.write(value) }

    // Swift takes "é" and "e" with a combining accent to be equal, and .NET does not.
    static func key(_ value: String) -> AnyHashable? { AnyHashable(Array(value.utf8)) }
}
