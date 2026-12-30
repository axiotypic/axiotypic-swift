import AxiotypicValues
import Foundation
import Testing

struct CalendarDateTests {
    @Test(arguments: ["0001-01-01", "1969-12-31", "1970-01-01", "2000-02-29", "2024-02-29", "9999-12-31"])
    func readsAndWritesText(_ text: String) throws {
        #expect(try #require(CalendarDate(text)).description == text)
    }

    @Test(arguments: [
        "", "0000-01-01", "2023-02-29", "1900-02-29", "2024-04-31", "2024-13-01", "2024-00-01", "2024-01-00",
        "2024-1-01", "2024-01-01T00:00:00", " 2024-01-01", "２０２４-01-01", "+024-01-01",
    ])
    func refusesOtherText(_ text: String) {
        #expect(CalendarDate(text) == nil)
    }

    @Test func countsEveryDayFromTheFirstToTheLast() throws {
        #expect(CalendarDate(year: 1970, month: 1, day: 1)?.daysSince1970 == 0)
        #expect(CalendarDate(daysSince1970: -719_162)?.description == "0001-01-01")
        #expect(CalendarDate(daysSince1970: 2_932_896)?.description == "9999-12-31")
        #expect(CalendarDate(daysSince1970: -719_163) == nil)
        #expect(CalendarDate(daysSince1970: 2_932_897) == nil)

        var previous = try #require(CalendarDate(daysSince1970: -719_162))
        for days in -719_161...2_932_896 {
            guard let date = CalendarDate(daysSince1970: days), date.daysSince1970 == days, date > previous else {
                Issue.record("Day \(days) is wrong.")
                return
            }
            previous = date
        }
    }

    @Test func codesAsText() throws {
        let dates = try JSONDecoder().decode([CalendarDate].self, from: Data(#"["2026-12-30"]"#.utf8))
        #expect(dates == [CalendarDate(year: 2026, month: 12, day: 30)])
        #expect(String(decoding: try JSONEncoder().encode(dates), as: UTF8.self) == #"["2026-12-30"]"#)
    }

    @Test func keepsTheTextOutOfErrors() {
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([CalendarDate].self, from: Data(#"["private"]"#.utf8))
        }
        #expect(!String(describing: error).contains("private"))
    }
}
