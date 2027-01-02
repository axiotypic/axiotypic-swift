import Foundation
import Testing

struct GraphFileTests {
    @Test func preservesZeroWidthSpaceInNamesAndReferences() throws {
        // .NET trims ordinary spaces but keeps U+200B as part of the variable name.
        let name = "\u{200B}Age\u{200B}"
        let source = "dag { \"  \(name)  \" [e] Y [o] \"  \(name)  \" -> Y }"
        let inputs = try GraphFile.read(Data(source.utf8)).inputs
        let saved = try GraphFile.write(inputs)
        let reopened = try GraphFile.read(saved).inputs
        let cause = try #require(reopened.cause)
        let variable = try #require(reopened.graph.variable(cause))
        #expect(variable.name.utf8.elementsEqual(name.utf8))
        #expect(reopened.graph.arrows.first?.from == cause)
    }

    @Test func comparesNamesWithOneToOneCaseMappings() throws {
        // Greek alpha with a subscript has a single capital form as well as a two-letter uppercase spelling.
        let text = "dag { \"\u{1F80}\" -> \"\u{1F88}\" }"
        #expect(throws: GraphFileError(problem: .duplicateName)) { try GraphFile.read(Data(text.utf8)) }
        // Expanding a single character into two would incorrectly merge these identifiers.
        let distinct = try GraphFile.read(Data("dag { \"\u{DF}\" -> SS }".utf8))
        #expect(distinct.inputs.graph.variables.count == 2)
    }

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

    @Test func drawingHeightRequiresAnInteger() throws {
        let study =
            #"{"format":"study-designer-causal-graph","version":1,"variables":[],"arrows":[],"adjusted":[],"lines":8}"#
        for value in ["8.0", "8e0", "2147483648"] {
            let invalid = study.replacingOccurrences(of: ":8}", with: ":\(value)}")
            #expect(throws: GraphFileError(problem: .notAGraph)) { try GraphFile.read(Data(invalid.utf8)) }
        }
        #expect(try GraphFile.read(Data(study.utf8)).inputs.graph.lines == 8)
        let large = study.replacingOccurrences(of: ":8}", with: ":100}")
        #expect(try GraphFile.read(Data(large.utf8)).inputs.graph.lines == StudyGraph.mostVariables)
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
