/// A date and a time of day, to 100 nanoseconds, which can have an offset from UTC.
///
/// Two values are equal only if their dates, times and offsets are. Compare ``ticksSince1970`` to ask whether they are
/// the same instant.
public struct DateTime: Hashable, Sendable {
    /// The number of ticks in a second.
    ///
    /// A tick is 100 nanoseconds.
    public static let ticksPerSecond: Int64 = 10_000_000

    private static let ticksPerDay = 86400 * ticksPerSecond
    /// The years 1 to 9999 in UTC, as ticks after the start of 1970.
    private static let instants = -62_135_596_800 * ticksPerSecond..<253_402_300_800 * ticksPerSecond

    /// The local date.
    public let date: CalendarDate
    /// The time of day, as a number of ticks after midnight.
    public let ticksSinceMidnight: Int64
    /// The minutes that the local time is ahead of UTC, or `nil` if the offset is not known.
    public let offsetMinutes: Int?

    /// Creates a date and time.
    ///
    /// It returns `nil` if the time is not within a day, the offset is beyond 14 hours, or the time in UTC is outside the
    /// years 1 to 9999.
    public init?(date: CalendarDate, ticksSinceMidnight: Int64 = 0, offsetMinutes: Int? = nil) {
        guard (0..<Self.ticksPerDay).contains(ticksSinceMidnight) else { return nil }
        guard (-840...840).contains(offsetMinutes ?? 0) else { return nil }
        self.date = date
        self.ticksSinceMidnight = ticksSinceMidnight
        self.offsetMinutes = offsetMinutes
        guard Self.instants.contains(ticksSince1970) else { return nil }
    }

    /// The number of ticks after the start of 1970 in UTC.
    ///
    /// A value without an offset counts as UTC.
    public var ticksSince1970: Int64 {
        let minutes = Int64(offsetMinutes ?? 0)
        return Int64(date.daysSince1970) * Self.ticksPerDay + ticksSinceMidnight - minutes * 60 * Self.ticksPerSecond
    }
}

extension DateTime: LosslessStringConvertible {
    /// Reads a date and time in ISO 8601 form, such as `2026-12-30T09:30:00.5Z` or `2026-12-30T09:30+01:00`.
    ///
    /// The seconds, their fraction and the offset are optional, and so is the whole time. A fraction can have up to 16
    /// digits, and those after the seventh are dropped. `24:00:00` is the start of the next day.
    public init?(_ description: String) {
        var reader = DigitReader(description)
        guard let date = reader.date() else { return nil }
        guard !reader.isAtEnd else {
            self.init(date: date)
            return
        }

        guard reader.skip("T"), let hour = reader.number(digits: 2), reader.skip(":") else { return nil }
        guard let minute = reader.number(digits: 2), minute < 60 else { return nil }
        var second = 0
        var fraction: Int64 = 0
        if reader.skip(":") {
            guard let value = reader.number(digits: 2), value < 60 else { return nil }
            second = value
            if reader.skip(".") {
                guard let value = reader.fraction(maximumDigits: 16) else { return nil }
                fraction = value
            }
        }

        var offsetMinutes: Int?
        if !reader.isAtEnd {
            guard let value = reader.offset(), reader.isAtEnd else { return nil }
            offsetMinutes = value
        }

        let ticks = Int64(hour * 3600 + minute * 60 + second) * Self.ticksPerSecond + fraction
        if ticks == Self.ticksPerDay {
            guard let next = CalendarDate(daysSince1970: date.daysSince1970 + 1) else { return nil }
            self.init(date: next, offsetMinutes: offsetMinutes)
        } else {
            self.init(date: date, ticksSinceMidnight: ticks, offsetMinutes: offsetMinutes)
        }
    }

    /// The date and time in ISO 8601 form.
    ///
    /// UTC is written as `Z`.
    public var description: String {
        guard let offsetMinutes else { return localDescription }
        return offsetMinutes == 0 ? localDescription + "Z" : localDescription + offsetDescription(offsetMinutes)
    }

    /// The date and time in ISO 8601 form, with UTC written as `+00:00`.
    ///
    /// It is `nil` if there is no offset.
    public var descriptionWithNumericOffset: String? {
        offsetMinutes.map { localDescription + offsetDescription($0) }
    }

    private var localDescription: String {
        let seconds = Int(ticksSinceMidnight / Self.ticksPerSecond)
        let time = [seconds / 3600, seconds / 60 % 60, seconds % 60].map { padded($0, to: 2) }.joined(separator: ":")
        var fraction = padded(Int(ticksSinceMidnight % Self.ticksPerSecond), to: 7)
        while fraction.hasSuffix("0") { fraction.removeLast() }
        return "\(date)T\(time)\(fraction.isEmpty ? "" : ".")\(fraction)"
    }

    private func offsetDescription(_ minutes: Int) -> String {
        "\(minutes < 0 ? "-" : "+")\(padded(abs(minutes) / 60, to: 2)):\(padded(abs(minutes) % 60, to: 2))"
    }
}

extension DateTime: Codable {
    /// Reads a date and time in ISO 8601 form.
    public init(from decoder: any Decoder) throws {
        self = try decodeText(from: decoder, as: "a date and time in ISO 8601 form")
    }

    /// Writes the date and time in ISO 8601 form.
    public func encode(to encoder: any Encoder) throws {
        try encodeText(of: self, to: encoder)
    }
}
