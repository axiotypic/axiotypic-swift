import Foundation
import Testing

struct GraphReferenceFileTests {
    private struct Cases: Decodable {
        let valid: [Valid]
        let invalid: [Invalid]
        let tolerances: Tolerances

        struct Tolerances: Decodable {
            let x, y: Double
        }
        struct Valid: Decodable {
            let name, text: String
            let problems: [String]
            let paddedTo: Int?
            let isDagitty: Bool?
            let saved: Saved?
        }
        struct Invalid: Decodable {
            let name, text, failure: String
            let line, column, paddedTo: Int?
            let repair: Repair?

            struct Repair: Decodable {
                let replace, with: String
            }
        }
    }

    private struct Analyses: Decodable {
        let analyses: [Analysis]
        struct Analysis: Decodable {
            let study: Saved
        }
    }

    // Decode the expected files separately. Missing coordinates ask the app to arrange the graph.
    private struct Saved: Codable {
        let format: String
        let version: Int
        var variables: [Variable]
        let arrows: [Arrow]
        let adjusted: [String]
        let cause, outcome: String?
        let people, targetPercent: Double?

        struct Variable: Codable {
            let name: String
            let isMeasured: Bool
            var x, y: Double?
        }
        struct Arrow: Codable {
            let from, to: String
            let effect: Double
        }
    }

    private func read<T: Decodable>(_ name: String) throws -> T {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("test-data/axiotypic-dotnet/\(name).json"))
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func pad(_ text: String, to length: Int?) -> String {
        guard let length else { return text }
        return text + String(repeating: " ", count: length - text.utf16.count)
    }

    @Test func opensAndSavesSharedFiles() throws {
        let cases: Cases = try read("study-designer-files")
        #expect(!cases.valid.isEmpty)
        for item in cases.valid {
            let data = Data(pad(item.text, to: item.paddedTo).utf8)
            let opened = try GraphFile.read(data)
            #expect((opened.note != nil) == (item.isDagitty == true), "\(item.name)")
            #expect(opened.inputs.problems.map(\.rawValue) == item.problems, "\(item.name)")
            let saved = try GraphFile.write(opened.inputs)
            let reopened = try GraphFile.read(saved)
            #expect(reopened.inputs == opened.inputs, "\(item.name)")
            #expect(try GraphFile.write(reopened.inputs) == saved)

            var expected = try item.saved ?? JSONDecoder().decode(Saved.self, from: data)
            let graph = opened.inputs.graph
            try #require(expected.variables.count == graph.variables.count)
            for (index, actual) in graph.variables.enumerated() {
                let variable = expected.variables[index]
                if let x = variable.x, let y = variable.y {
                    #expect(abs(actual.x - x) <= cases.tolerances.x)
                    #expect(abs(actual.y - y) <= cases.tolerances.y)
                } else {
                    #expect((0...1).contains(actual.x) && (0...1).contains(actual.y))
                    for arrow in graph.arrows where arrow.to == actual.id {
                        let parent = try #require(graph.variable(arrow.from))
                        #expect(parent.y < actual.y)
                    }
                }
                expected.variables[index].x = actual.x
                expected.variables[index].y = actual.y
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            #expect(try encoder.encode(expected) == saved, "\(item.name)")
        }
    }

    @Test func rejectsSharedFilesForTheExpectedReason() throws {
        let cases: Cases = try read("study-designer-files")
        #expect(!cases.invalid.isEmpty)
        for item in cases.invalid {
            let text = pad(item.text, to: item.paddedTo)
            do {
                _ = try GraphFile.read(Data(text.utf8))
                Issue.record("Accepted \(item.name)")
            } catch let error as GraphFileError {
                #expect(error.problem.rawValue == item.failure, "\(item.name)")
                #expect(error.line == item.line && error.column == item.column, "\(item.name)")
            }
            if let repair = item.repair {
                let fixed = text.replacingOccurrences(of: repair.replace, with: repair.with, options: .literal)
                _ = try GraphFile.read(Data(fixed.utf8))
            }
        }
    }

    @Test func studyFilesFromTheSharedAnalyses() throws {
        let cases: Analyses = try read("study-designer-graphs")
        #expect(!cases.analyses.isEmpty)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        for example in cases.analyses {
            let data = try encoder.encode(example.study)
            let opened = try GraphFile.read(data)
            #expect(try GraphFile.write(opened.inputs) == data)
        }
    }
}
