import AxiotypicValues
import Foundation
import Testing

struct TimestampTests {
    @Test(arguments: [-62_135_596_800_000, -1, 0, 1, 1_735_689_600_123, 253_402_300_799_999] as [Int64])
    func survivesFoundationDates(_ milliseconds: Int64) throws {
        let timestamp = try #require(Timestamp(millisecondsSince1970: milliseconds))
        #expect(Timestamp(timestamp.date) == timestamp)
    }

    @Test func takesTheNearestMillisecond() {
        #expect(Timestamp(Date(timeIntervalSince1970: 1.0006))?.millisecondsSince1970 == 1001)
        #expect(Timestamp(Date(timeIntervalSince1970: 1.0004))?.millisecondsSince1970 == 1000)
        #expect(Timestamp(Date(timeIntervalSince1970: -1.0006))?.millisecondsSince1970 == -1001)
    }

    @Test func refusesOtherYears() {
        #expect(Timestamp(millisecondsSince1970: -62_135_596_800_001) == nil)
        #expect(Timestamp(millisecondsSince1970: 253_402_300_800_000) == nil)
        #expect(Timestamp(Date(timeIntervalSince1970: .infinity)) == nil)
        #expect(Timestamp(Date.distantFuture) != nil)
    }
}
