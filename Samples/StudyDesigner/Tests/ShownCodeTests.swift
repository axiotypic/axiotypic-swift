#if os(macOS)
    import AxiotypicStatistics
    import Foundation
    import Testing

    struct ShownCodeTests {
        @Test func runSwiftShownOnPage() async throws {
            let files = FileManager.default
            let temporary = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try files.createDirectory(at: temporary, withIntermediateDirectories: true)
            defer { try? files.removeItem(at: temporary) }

            // Build the public module separately. The example must work outside the app and its test target.
            let library = repository.appendingPathComponent("Sources/AxiotypicStatistics")
            let sources = try files.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "swift" }.map(\.path)
            let compiler = URL(fileURLWithPath: "/usr/bin/xcrun")
            let flags = ["--sdk", "macosx", "swiftc", "-swift-version", "6"]
            try run(
                compiler,
                flags + [
                    "-emit-library", "-emit-module", "-module-name", "AxiotypicStatistics",
                    "-o", "libAxiotypicStatistics.dylib",
                ] + sources, in: temporary)

            let planner = StudyPlanner()
            let graph = try CausalInputs.tutoring().applying(.rename(3, "A | B <tag> \"text\" \\(gain)"))
            let analysis = try await CausalAnalyst().analyze(graph)
            let transferred = try #require(analysis.plan(from: StudyInputs()))
            for inputs in [
                transferred,
                StudyInputs(gain: "5"),
                StudyInputs(design: .paired, claim: .gainOrLoss, gain: "1.234567", uncertain: false),
                StudyInputs(design: .oneGroup, claim: .gainOrLoss, gain: "5", target: "98"),
                StudyInputs(gain: "0.01", gainSpread: "0.003"),
            ] {
                let request = try #require(inputs.request)
                let page = try await planner.plan(request)
                if inputs.design == .regression {
                    for format in [ReportFormat.markdown, .html] {
                        let report = page.report(format)
                        #expect(report.contains("&lt;tag>") || report.contains("&lt;tag&gt;"))
                    }
                }
                try page.code.write(
                    to: temporary.appendingPathComponent("main.swift"), atomically: true, encoding: .utf8)
                let helper = repository.appendingPathComponent("Samples/StudyDesigner/Core/RegressionTest.swift")
                let additional = inputs.design == .regression ? [helper.path] : []
                try run(
                    compiler,
                    flags + [
                        "-I", ".", "-L", ".", "-lAxiotypicStatistics", "main.swift", "-o", "example",
                    ] + additional, in: temporary)
                let output = try run(temporary.appendingPathComponent("example"), [], in: temporary)
                var expected = [
                    "Power \(page.result.power)", "Wrong-sign rate \(page.result.wrongSignRate)",
                    "Exaggeration \(page.result.exaggeration)", "Smallest detectable gain \(page.smallestGain)",
                    "Size for power \(size(page.powerSize))",
                ]
                if let probability = page.success, let needed = page.successSize {
                    expected += [
                        "Probability of success \(probability)", "Size for success \(size(needed))",
                        "Ceiling \(needed.ceiling)",
                    ]
                }
                #expect(output.split(separator: "\n").map(String.init) == expected)
            }
        }

        private func size(_ plan: StudySize) -> String {
            switch plan.status {
            case .found: String(plan.size ?? 0)
            case .outOfReach: "Out of reach"
            case .largestSizeTooSmall: "Over 1000000"
            }
        }

        @discardableResult
        private func run(_ tool: URL, _ arguments: [String], in directory: URL) throws -> String {
            let process = Process()
            process.executableURL = tool
            process.arguments = arguments
            process.currentDirectoryURL = directory
            let output = Pipe()
            process.standardOutput = output
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
            return String(decoding: data, as: UTF8.self)
        }
    }
#endif
