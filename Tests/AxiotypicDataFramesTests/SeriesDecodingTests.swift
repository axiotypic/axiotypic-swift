import AxiotypicDataFrames
import Foundation
import Testing

struct SeriesDecodingTests {
    @Test func keepsLabelsWithTheirValuesWhenTheDecoderConvertsPropertyNames() throws {
        let json = #"{"vec":{"d":"int32","v":[1,2]},"lbl":{"d":"int32","l":2,"v":{"aZ":1,"a_a":2}}}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let series = try decoder.decode(Series.self, from: Data(json.utf8))
        #expect(series.valueLabels == ["aZ", "a_a"])
    }

    @Test(arguments: ["int32", "unknown"])
    func refusesLengthsThatRoundToTheNumberOfValues(_ type: String) {
        let json = #"{"col":[{"vec":{"d":"\#(type)","l":1.00000000000000001,"v":[1]}}]}"#
        #expect(throws: DecodingError.self) { try PartialDataFrame(json: Data(json.utf8)) }
    }
}
