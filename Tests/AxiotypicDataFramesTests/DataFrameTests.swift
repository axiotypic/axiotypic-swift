import AxiotypicDataFrames
import AxiotypicValues
import Foundation
import Testing

struct DataFrameTests {
    @Test func writesWhatItReads() throws {
        let months = [CalendarDate(year: 2026, month: 10, day: 1), CalendarDate(year: 2026, month: 11, day: 1)]
        let frame = try DataFrame(
            name: "words",
            columns: [
                Series(name: "month", values: .date(months)),
                Series(name: "learned", values: .int32([12, nil]), allowsMissing: true),
                Series(
                    name: "level",
                    values: .int8([1, 0]),
                    categories: Categories(.int8([0, 1]), isOrdered: true),
                    labels: Labels(["Emerging", "Achieved"], for: .int8([0, 1]))
                ),
            ]
        )

        let read = try DataFrame(json: frame.json())
        #expect(read.rowCount == 2)
        #expect(read["month"]?.values == .date(months))
        #expect(read["learned"]?.values.doubles == [12, nil])
        #expect(read["level"]?.valueLabels == ["Achieved", "Emerging"])
        #expect(read["other"] == nil)
        // Labels from JSON are in alphabetical order.
        #expect(read["level"]?.labels == Labels(["Achieved", "Emerging"], for: .int8([1, 0])))
    }

    @Test func writesTheTypeBeforeTheValues() throws {
        let frame = try DataFrame(columns: [Series(values: .float64([1, -0.0, .nan, .infinity]))])
        let json = String(decoding: try frame.json(), as: UTF8.self)
        #expect(json == #"{"col":[{"vec":{"d":"float64","l":4,"v":[1,-0,"NaN","Infinity"]}}]}"#)
    }

    @Test func isNotEqualToACopyIfItContainsNaN() throws {
        let frame = try DataFrame(columns: [Series(values: .float64([1, .nan]))])
        let copy = try DataFrame(json: frame.json())
        #expect(copy != frame)
        #expect(try copy.json() == frame.json())
    }

    @Test func findsAColumnByItsExactName() throws {
        let frame = try DataFrame(
            columns: [Series(name: "\u{e9}", values: .int8([1])), Series(name: "e\u{301}", values: .bool([true]))]
        )
        #expect(frame["\u{e9}"]?.values == .int8([1]))
        #expect(frame["e\u{301}"]?.values == .bool([true]))
        #expect(try DataFrame(json: frame.json())["e\u{301}"]?.values == .bool([true]))
    }

    @Test(arguments: [
        (#"["private"]"#, "int32"), ("[4242.5]", "int32"), ("[4242]", "int8"), (#"["private"]"#, "date"),
        ("[4242e99]", "decimal"),
    ])
    func keepsValuesOutOfErrors(_ values: String, _ type: String) {
        let json = #"{"col":[{"name":"a","vec":{"d":"\#(type)","l":1,"v":\#(values)}}]}"#
        let error = #expect(throws: DecodingError.self) { try DataFrame(json: Data(json.utf8)) }
        let text = String(describing: error)
        #expect(!text.contains("private") && !text.contains("4242"))
    }

    @Test(arguments: [#"{"private":"4242"}"#, #"{"private":4242.5}"#, #"{"private":{"private":4242}}"#])
    func keepsLabelsOutOfErrors(_ labels: String) {
        let json = #"{"vec":{"d":"int32","v":[1]},"lbl":{"d":"int32","l":1,"v":\#(labels)}}"#
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Series.self, from: Data(json.utf8))
        }
        let text = String(describing: error)
        #expect(text.contains("lbl") && !text.contains("private") && !text.contains("4242"))
    }

    @Test func refusesColumnsOfDifferentLengths() {
        #expect(throws: DataFrameError.self) {
            try DataFrame(columns: [Series(values: .bool([true])), Series(values: .bool([]))])
        }
    }
}

struct UnknownTypeTests {
    private static let json = #"""
        {"name":"f","col":[
          {"name":"a","vec":{"d":"int32","l":1,"v":[4242]}},
          {"name":"b","cat":{"d":"int128","v":[1]},"lbl":null,"vec":{"d":"Int128","l":1,"v":[1]}},
          {"vec":{"d":"na_uuid","v":[null]}}
        ]}
        """#

    @Test func refusesTheFrameAndNamesTheType() throws {
        let error = #expect(throws: DecodingError.self) { try DataFrame(json: Data(Self.json.utf8)) }
        let text = String(describing: error)
        #expect(text.contains("Int128") && !text.contains("4242"))
    }

    @Test func leavesOutTheColumnsIfAsked() throws {
        let frame = try PartialDataFrame(json: Data(Self.json.utf8)).frame
        #expect(frame.name == "f")
        #expect(frame.columns == [try Series(name: "a", values: .int32([4242]))])
        #expect(frame.unsupportedColumns.map(\.name) == ["b", nil])
        #expect(frame.unsupportedColumns.map(\.type) == ["Int128", "na_uuid"])
    }

    @Test func refusesToWriteAFrameThatLacksColumns() throws {
        let partial = try PartialDataFrame(json: Data(Self.json.utf8))
        for write in [{ try partial.frame.json() }, { try JSONEncoder().encode(partial) }] {
            let error = #expect(throws: EncodingError.self) { try write() }
            #expect(!String(describing: error).contains("4242"))
        }
    }

    @Test func canBeAPropertyOfAnotherType() throws {
        struct Report: Codable, Hashable { let frame: PartialDataFrame }
        let read = try JSONDecoder().decode(Report.self, from: Data(#"{"frame":\#(Self.json)}"#.utf8))
        #expect(read.frame.frame.unsupportedColumns.count == 2)

        let whole = Report(frame: PartialDataFrame(try DataFrame(columns: [Series(values: .bool([true]))])))
        #expect(try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(whole)) == whole)
    }

    @Test(arguments: [
        #"{"vec":{"d":"new","v":[1]},"other":1}"#, #"{"vec":{"d":"new","v":[1],"other":1}}"#,
        #"{"vec":{"d":"new","v":[1],"ord":true}}"#, #"{"vec":{"d":"new"}}"#, #"{"vec":{"d":"new","v":{"a":1}}}"#,
        #"{"vec":{"d":"new","l":2,"v":[1]}}"#, #"{"vec":{"d":"new","v":[[4242]]}}"#,
        #"{"vec":{"d":"new","v":[{"a":4242}]}}"#, #"{"vec":{"d":"new","v":[1,2]}}"#,
        #"{"name":1,"vec":{"d":"new","v":[1]}}"#,
        #"{"cat":{"d":"int32","v":[1]},"vec":{"d":"new","v":[1]}}"#,
        #"{"cat":{"d":"new","ord":1,"v":[1]},"vec":{"d":"new","v":[1]}}"#,
        #"{"cat":{"d":"new","v":[1]},"vec":{"d":"int32","v":[1]}}"#,
        #"{"lbl":{"d":"new","v":{"A":1}},"vec":{"d":"new","v":[1]}}"#,
        #"{"lbl":{"d":"new","l":1,"v":{"4242":[1]}},"vec":{"d":"new","v":[1]}}"#,
        #"{"lbl":{"d":"new","l":1,"ord":true,"v":{"A":1}},"vec":{"d":"new","v":[1]}}"#,
    ])
    func stillRefusesOtherProblems(_ column: String) {
        let json = #"{"col":[{"vec":{"d":"int32","v":[1]}},\#(column)]}"#
        let error = #expect(throws: DecodingError.self) { try PartialDataFrame(json: Data(json.utf8)) }
        #expect(!String(describing: error).contains("4242"))
    }
}

struct SeriesTests {
    @Test func refusesAMissingValueUnlessTheTypeAllowsIt() throws {
        #expect(throws: DataFrameError.self) { try Series(values: .int32([1, nil])) }
        #expect(throws: Never.self) { try Series(values: .int32([1, nil]), allowsMissing: true) }
    }

    @Test func refusesValuesThatNETCannotRead() {
        #expect(throws: DataFrameError.self) { try Series(values: .int16([.max]), allowsMissing: true) }
        #expect(throws: DataFrameError.self) { try Series(values: .float16([70000])) }
        #expect(throws: DataFrameError.self) { try Series(values: .char(["😀"])) }
        #expect(throws: DataFrameError.self) { try Series(values: .decimal([Decimal(string: "1e-29")])) }
        #expect(throws: DataFrameError.self) { try Series(values: .datetimeoffset([DateTime("2026-12-30T09:30")])) }
    }

    @Test func readsOtherSpellingsOfNumbers() throws {
        let json = #"{"vec":{"d":"NA_Float64","v":["nan","NULL","INFINITY","-infinity",1E2,1.50]}}"#
        let series = try JSONDecoder().decode(Series.self, from: Data(json.utf8))
        #expect(series.values == .float64([nil, nil, .infinity, -.infinity, 100, 1.5]))
    }

    /// A `Double` can't hold the last digits of these numbers, which decide the direction.
    @Test(
        arguments: [
            ("1.000488281250000001", 1.0009766), ("1.00048828125", 1), ("1.000488281249999999", 1),
            ("1.001464843750000001", 1.0019531), ("1.00146484375", 1.0019531), ("1.001464843749999999", 1.0009766),
            ("-1.000488281250000001", -1.0009766), ("-1.001464843749999999", -1.0009766),
            // The middle of 0 and the smallest number, and of the largest number and the first that is too large.
            ("2.98023223876953125000001e-8", 5.9604645e-8), ("2.98023223876953125e-8", 0),
            ("65519.9999999999999999", 65504),
        ] as [(String, Float)])
    func roundsAFloat16Once(_ number: String, _ expected: Float) throws {
        let json = #"{"vec":{"d":"float16","v":[\#(number)]}}"#
        #expect(try JSONDecoder().decode(Series.self, from: Data(json.utf8)).values == .float16([expected]))
    }

    @Test func readsTheLargestWholeNumbersInOtherSpellings() throws {
        func read(_ type: String, _ number: String) throws -> SeriesValues {
            let json = #"{"vec":{"d":"\#(type)","v":[\#(number)]}}"#
            return try JSONDecoder().decode(Series.self, from: Data(json.utf8)).values
        }
        #expect(try read("int64", "9223372036854775807.0") == .int64([.max]))
        #expect(try read("int64", "-9.223372036854775808e18") == .int64([.min]))
        #expect(try read("uint64", "18446744073709551615.0") == .uint64([.max]))
        #expect(throws: DecodingError.self) { try read("int64", "9223372036854775807.5") }
        #expect(throws: DecodingError.self) { try read("int64", "9223372036854775808.0") }
        #expect(throws: DecodingError.self) { try read("int32", "2147483648.0") }
        #expect(try read("int32", "0.0000") == .int32([0]))
        #expect(try read("int64", "-9007199254740993.0") == .int64([-9_007_199_254_740_993]))
        #expect(try read("int64", "-9.007199254740993e15") == .int64([-9_007_199_254_740_993]))
        #expect(try read("uint64", "9007199254740993.0") == .uint64([9_007_199_254_740_993]))
        #expect(throws: DecodingError.self) { try read("uint64", "9007199254740993.5") }
        #expect(throws: DecodingError.self) { try read("datetime64", "1735689600123.00001") }
    }

    @Test func readsZeroAtAnyDecimalScale() throws {
        let json = #"{"vec":{"d":"decimal","v":[0e-50,0e-999999999]}}"#
        #expect(try JSONDecoder().decode(Series.self, from: Data(json.utf8)).values == .decimal([0, 0]))
        let tiny = #"{"vec":{"d":"decimal","v":[5e-324]}}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Series.self, from: Data(tiny.utf8)) }
    }

    @Test func cannotDetectAFractionBeyondDecimalPrecision() throws {
        let json = #"{"vec":{"d":"int32","v":[1.00000000000000000000000000000000000000001]}}"#
        #expect(try JSONDecoder().decode(Series.self, from: Data(json.utf8)).values == .int32([1]))
    }

    @Test func refusesCategoriesAndLabelsThatDoNotFit() {
        let values = SeriesValues.string(["a", "b"])
        #expect(throws: DataFrameError.self) { try Series(values: values, categories: Categories(.string(["a"]))) }
        #expect(throws: DataFrameError.self) { try Series(values: values, categories: Categories(.int8([1]))) }
        #expect(throws: DataFrameError.self) {
            try Series(values: values, labels: Labels(["A"], for: .string(["a", "b"])))
        }
        #expect(throws: DataFrameError.self) {
            try Series(values: values, labels: Labels(["A", "A"], for: .string(["a", "b"])))
        }
        #expect(throws: DataFrameError.self) { try Series(values: values, labels: Labels(["A"], for: .string([]))) }
        #expect(throws: DataFrameError.self) { try Series(values: values, labels: Labels([], for: .string(["a"]))) }
    }

    @Test func takesAnEmptySetOfLabelsToBeNone() throws {
        #expect(try Series(values: .int8([1]), labels: Labels([], for: .int8([]))).labels == nil)
    }

    @Test func refusesLabelsThatJSONWouldMerge() {
        let labels = Labels(["\u{e9}", "e\u{301}"], for: .int8([1, 2]))
        #expect(throws: DataFrameError.self) { try Series(values: .int8([1]), labels: labels) }
        let json =
            "{\"vec\":{\"d\":\"int8\",\"v\":[1]},\"lbl\":{\"d\":\"int8\",\"l\":2,\"v\":{\"\u{e9}\":1,\"e\u{301}\":2}}}"
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Series.self, from: Data(json.utf8)) }
    }

    @Test func keepsTextThatSwiftTakesToBeEqual() throws {
        let values = SeriesValues.string(["\u{e9}", "e\u{301}"])
        #expect(throws: Never.self) { try Series(values: values, categories: Categories(values)) }
    }
}
