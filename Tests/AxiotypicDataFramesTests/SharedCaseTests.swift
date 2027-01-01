import AxiotypicDataFrames
import Foundation
import Testing

/// Checks that Swift accepts, rejects and writes what .NET does.
struct SharedCaseTests {
    /// What .NET rejects and Swift accepts.
    private static let acceptedHere: Set<String> = [
        // JSONDecoder drops a fraction that is too small for a double.
        "int32: 1.00000000000000001", "int32: 1e-999999999", "int64: 1e-999999999", "int64: 9007199254740993.5",
        // A Decoder does not show repeated properties or the order of properties.
        "a repeated type", "repeated values", "a repeated name", "repeated columns", "the values before the type",
        "labels before their type", "labels before their length",
        // JSONDecoder reads 1.0 and 1e0 as the whole number 1.
        "a length with a fraction", "a length with an exponent", "a number of categories with a fraction",
        "a number of categories with an exponent", "a number of labels with a fraction",
        "a number of labels with an exponent",
    ]

    /// What .NET reads and JSONDecoder rejects, because the exponent is out of range.
    private static let rejectedHere: Set<String> = [
        "float64 from other spellings", "numbers too small for a float64",
        "decimals that are 0 with an extreme exponent",
    ]

    @Test(arguments: SharedCases.all.series.filter(\.isAccepted))
    func readsAndWritesSeries(_ shared: SharedCase) throws {
        guard !Self.rejectedHere.contains(shared.name) else {
            #expect(throws: DecodingError.self) { try rewrite(shared.json, as: Series.self) }
            return
        }
        try expect(rewrite(shared.json, as: Series.self), means: shared.writes ?? shared.json)
    }

    @Test(arguments: SharedCases.all.frames.filter(\.isAccepted))
    func readsAndWritesFrames(_ shared: SharedCase) throws {
        try expect(rewrite(shared.json, as: DataFrame.self), means: shared.writes ?? shared.json)
    }

    @Test(arguments: SharedCases.all.series.filter { !$0.isAccepted })
    func rejectsSeries(_ shared: SharedCase) {
        reject(shared, as: Series.self)
    }

    @Test(arguments: SharedCases.all.frames.filter { !$0.isAccepted })
    func rejectsFrames(_ shared: SharedCase) {
        reject(shared, as: DataFrame.self)
    }

    @Test func leavesOutColumnsOfAnUnknownTypeIfAsked() throws {
        let cases = SharedCases.all.frames.filter { $0.withoutUnknown != nil }
        try #require(!cases.isEmpty)
        for shared in cases {
            let frame = try PartialDataFrame(json: Data(shared.json.utf8)).frame
            let expected = try DataFrame(json: Data(#require(shared.withoutUnknown).utf8))
            #expect(frame.name == expected.name && frame.columns == expected.columns, "\(shared.name)")
            #expect(!frame.unsupportedColumns.isEmpty, "\(shared.name)")
        }
    }

    @Test(arguments: SharedCases.all.limits)
    func hasTheLimitsOfNET(_ shared: SharedLimit) throws {
        if shared.rejected == true {
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(Series.self, from: shared.data) }
        } else {
            let series = try JSONDecoder().decode(Series.self, from: shared.data)
            let counts = [series.count, series.categories?.values.count ?? 0, series.labels?.names.count ?? 0]
            #expect(counts.max() == shared.count)
        }
    }

    @Test func readsTheSameAsAPartialDataFrame() {
        let series = SharedCases.all.series.map { #"{"col":[\#($0.json)]}"# }
        for json in SharedCases.all.frames.filter({ $0.withoutUnknown == nil }).map(\.json) + series {
            let whole = try? rewrite(json, as: DataFrame.self)
            #expect(whole == (try? rewrite(json, as: PartialDataFrame.self)), "\(json)")
        }
    }

    @Test(arguments: [
        "records-analysis-frame.json", "records-analysis-numeric-edge-cases.json", "records-analysis-ordinal.json",
    ])
    func writesFramesFromNETBackUnchanged(_ file: String) throws {
        let text = String(decoding: try sharedData(file), as: UTF8.self)
        try expect(rewrite(text, as: DataFrame.self), means: text)
    }

    private func rewrite<Value: Codable>(_ json: String, as _: Value.Type) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let value = try JSONDecoder().decode(Value.self, from: Data(json.utf8))
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func expect(_ json: String, means expected: String) throws {
        let decoder = JSONDecoder()
        let actual = try decoder.decode(JSONValue.self, from: Data(json.utf8))
        #expect(try actual == decoder.decode(JSONValue.self, from: Data(expected.utf8)), "Wrote \(json)")
    }

    private func reject(_ shared: SharedCase, as type: (some Codable).Type) {
        if Self.acceptedHere.contains(shared.name) {
            #expect(throws: Never.self) { try rewrite(shared.json, as: type) }
        } else {
            #expect(throws: DecodingError.self) { try rewrite(shared.json, as: type) }
        }
    }
}
