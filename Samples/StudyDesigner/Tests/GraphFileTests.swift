import Foundation
import Testing

struct GraphFileTests {
    @Test func incompleteQuestionSurvivesSaving() throws {
        let opened = try GraphFile.read(Data("dag { T [e] T -> Y }".utf8))
        #expect(opened.note?.contains("0.2") == true)
        #expect(opened.inputs.problems == [.outcome])
        let saved = try GraphFile.write(opened.inputs)
        let reopened = try GraphFile.read(saved)
        #expect(reopened.note == nil)
        #expect(reopened.inputs == opened.inputs)
    }

    @Test func checksByteLimitBeforeDecodingAndDoesNotAcceptInvalidUTF8() throws {
        let wide = "dag { A }" + String(repeating: "\u{3000}", count: 333_331)
        #expect(wide.utf16.count < GraphFile.largestFile)
        #expect(throws: GraphFileError(problem: .tooLarge)) { try GraphFile.read(Data(wide.utf8)) }
        #expect(throws: GraphFileError(problem: .notAGraph)) { try GraphFile.read(Data([0xFF])) }
    }

    @Test func escapedKeysAndPunctuationInNames() throws {
        let study = #"{"format":"study-designer-causal-graph","version":1,"variables":[],"arrows":[],"adjusted":[]}"#
        let escaped = #""\u0076\u0065\u0072\u0073\u0069\u006f\u006e":1,"version":1"#
        for change in [escaped, #""Version":1,"version":1"#, #""version":1.0"#] {
            let invalid = study.replacingOccurrences(of: #""version":1"#, with: change)
            #expect(throws: GraphFileError(problem: .notAGraph)) { try GraphFile.read(Data(invalid.utf8)) }
        }
        let imported = try GraphFile.read(Data(#"dag { "a\"},]:b" -> X }"#.utf8))
        let data = try GraphFile.write(imported.inputs)
        #expect(try GraphFile.read(data).inputs == imported.inputs)
    }
}
