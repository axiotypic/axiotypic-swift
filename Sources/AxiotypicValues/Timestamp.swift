public import Foundation

/// An instant in UTC, to the millisecond, from the start of year 1 to the end of year 9999.
public struct Timestamp: Hashable, Sendable {
    /// The milliseconds after the start of 1970, which are negative for an earlier instant.
    public let millisecondsSince1970: Int64

    /// Creates an instant, or returns `nil` if it is out of range.
    public init?(millisecondsSince1970: Int64) {
        guard (-62_135_596_800_000...253_402_300_799_999).contains(millisecondsSince1970) else { return nil }
        self.millisecondsSince1970 = millisecondsSince1970
    }

    /// Creates the instant nearest to `date`, or returns `nil` if it is out of range.
    public init?(_ date: Date) {
        guard let milliseconds = Int64(exactly: (date.timeIntervalSince1970 * 1000).rounded()) else { return nil }
        self.init(millisecondsSince1970: milliseconds)
    }

    /// The instant as a Foundation date.
    public var date: Date {
        Date(timeIntervalSince1970: Double(millisecondsSince1970) / 1000)
    }
}

extension Timestamp: Comparable {
    /// Whether `left` is the earlier instant.
    public static func < (left: Self, right: Self) -> Bool {
        left.millisecondsSince1970 < right.millisecondsSince1970
    }
}
