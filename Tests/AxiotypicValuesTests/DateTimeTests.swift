import AxiotypicValues
import Testing

struct DateTimeTests {
    @Test(arguments: [
        ("2024-02-29T09:30:00", "2024-02-29T09:30:00"),
        ("2024-02-29T09:30:00Z", "2024-02-29T09:30:00Z"),
        ("2024-02-29T09:30:00+00:00", "2024-02-29T09:30:00Z"),
        ("2024-02-29T09:30:00.0000001-05:30", "2024-02-29T09:30:00.0000001-05:30"),
        ("2024-02-29T09:30:00.1234567890123456Z", "2024-02-29T09:30:00.1234567Z"),
        ("2024-02-29T09:30+14:00", "2024-02-29T09:30:00+14:00"),
        ("2024-02-29", "2024-02-29T00:00:00"),
        ("2024-02-29T24:00:00", "2024-03-01T00:00:00"),
        ("0001-01-01T01:00:00+01:00", "0001-01-01T01:00:00+01:00"),
        ("9999-12-31T22:59:59.9999999-01:00", "9999-12-31T22:59:59.9999999-01:00"),
    ])
    func writesOneFormForEachValue(_ text: String, _ expected: String) throws {
        #expect(try #require(DateTime(text)).description == expected)
    }

    @Test(arguments: [
        "", "2023-02-29T00:00:00", "2024-02-29T", "2024-02-29T09", "2024-02-29T9:30:00", "2024-02-29 09:30:00",
        "2024-02-29T09:30:", "2024-02-29T09:30:00.", "2024-02-29T09:30:00.12345678901234567", "2024-02-29T09:60:00",
        "2024-02-29T23:59:60", "2024-02-29T24:00:01", "2024-02-29T25:00:00", "9999-12-31T24:00:00",
        "2024-02-29T09:30:00z", "2024-02-29T09:30:00+1", "2024-02-29T09:30:00+14:01", "2024-02-29T09:30:00+01:60",
        "2024-02-29T09:30:00ZZ", "0001-01-01T00:59:59.9999999+01:00", "9999-12-31T23:00:00-01:00",
    ])
    func refusesOtherText(_ text: String) {
        #expect(DateTime(text) == nil)
    }

    @Test func comparesInstantsWithDifferentOffsets() throws {
        let ahead = try #require(DateTime("2024-01-01T10:00:00+01:00"))
        let utc = try #require(DateTime("2024-01-01T09:00:00Z"))
        #expect(ahead != utc)
        #expect(ahead.ticksSince1970 == utc.ticksSince1970)
        #expect(utc.ticksSince1970 == 1_704_099_600 * DateTime.ticksPerSecond)
    }

    @Test func writesUTCAsANumberOnRequest() {
        #expect(DateTime("2024-01-01T09:00:00Z")?.descriptionWithNumericOffset == "2024-01-01T09:00:00+00:00")
        #expect(DateTime("2024-01-01T09:00:00")?.descriptionWithNumericOffset == nil)
    }
}
