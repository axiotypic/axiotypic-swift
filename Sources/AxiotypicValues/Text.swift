/// Reads the parts of a date or time from ASCII text.
///
/// Each method moves past what it reads.
struct DigitReader {
    private var rest: Substring.UTF8View

    init(_ text: String) {
        rest = text[...].utf8
    }

    var isAtEnd: Bool { rest.isEmpty }

    /// Moves past `character` if it comes next.
    mutating func skip(_ character: Unicode.Scalar) -> Bool {
        guard let first = rest.first, first == UInt8(ascii: character) else { return false }
        rest.removeFirst()
        return true
    }

    /// Reads a whole number that has exactly this many digits.
    mutating func number(digits count: Int) -> Int? {
        let digits = rest.prefix(count)
        guard digits.count == count, digits.allSatisfy(isDigit) else { return nil }
        rest = rest.dropFirst(count)
        return digits.reduce(0) { $0 * 10 + Int($1 - UInt8(ascii: "0")) }
    }

    /// Reads the digits after a decimal point as units of 0.0000001, and drops any beyond the seventh.
    mutating func fraction(maximumDigits: Int) -> Int64? {
        let digits = rest.prefix(while: isDigit)
        guard (1...maximumDigits).contains(digits.count) else { return nil }
        rest = rest.dropFirst(digits.count)
        let units = digits.prefix(7).reduce(0) { $0 * 10 + Int64($1 - UInt8(ascii: "0")) }
        return (digits.count..<max(7, digits.count)).reduce(units) { units, _ in units * 10 }
    }

    /// Reads `yyyy-MM-dd`.
    mutating func date() -> CalendarDate? {
        guard let year = number(digits: 4), skip("-"), let month = number(digits: 2), skip("-") else { return nil }
        guard let day = number(digits: 2) else { return nil }
        return CalendarDate(year: year, month: month, day: day)
    }

    /// Reads `Z` or an offset such as `+01:00`, in minutes.
    mutating func offset() -> Int? {
        if skip("Z") { return 0 }
        let isBehind = skip("-")
        guard isBehind || skip("+"), let hours = number(digits: 2), skip(":") else { return nil }
        guard let minutes = number(digits: 2), minutes < 60 else { return nil }
        return (isBehind ? -1 : 1) * (hours * 60 + minutes)
    }
}

private func isDigit(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
}

func padded(_ number: Int, to width: Int) -> String {
    let digits = String(number)
    return String(repeating: "0", count: max(0, width - digits.count)) + digits
}

/// Decodes a value from its text.
///
/// The error does not contain the text, which can be personal.
func decodeText<Value: LosslessStringConvertible>(from decoder: any Decoder, as expected: String) throws -> Value {
    let container = try decoder.singleValueContainer()
    guard let value = Value(try container.decode(String.self)) else {
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected \(expected).")
    }
    return value
}

func encodeText(of value: some LosslessStringConvertible, to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(value.description)
}
