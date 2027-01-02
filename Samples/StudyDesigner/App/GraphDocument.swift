import SwiftUI
import UniformTypeIdentifiers

// The exporter writes the committed snapshot, independent of any later edits.
struct GraphDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let inputs: CausalInputs

    init(_ inputs: CausalInputs) {
        self.inputs = inputs
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw GraphProblem.notAGraph }
        inputs = try GraphFile.read(data).inputs
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(regularFileWithContents: GraphFile.write(inputs))
    }
}
