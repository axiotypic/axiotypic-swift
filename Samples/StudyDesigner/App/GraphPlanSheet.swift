import SwiftUI
import UniformTypeIdentifiers

struct GraphPlanSheet: View {
    @Binding var inputs: StudyInputs
    @Environment(\.dismiss) private var dismiss
    @State private var analyst = CausalAnalyst()
    @State private var graph: CausalInputs?
    @State private var analysis: CausalAnalysis?
    @State private var importing = false
    @State private var failure: String?
    @State private var note: String?

    private var transfer: StudyInputs? {
        guard let graph, let analysis, graph.hasSameResults(as: analysis.inputs) else { return nil }
        return analysis.plan(from: inputs)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Use tutoring example") { loadExample() }
                    Button("Open graph file…") { importing = true }
                } footer: {
                    Text("Open a Study Designer JSON file or a DAGitty text file with a cause and an outcome.")
                }
                if let note { Text(note) }
                if let graph, let cause = graph.cause.flatMap(graph.graph.variable),
                    let outcome = graph.outcome.flatMap(graph.graph.variable)
                {
                    Section("Question") {
                        LabeledContent("Cause", value: cause.name)
                        LabeledContent("Outcome", value: outcome.name)
                        LabeledContent("People", value: StudyText.count(Int(graph.people ?? 0)))
                    }
                    let candidates = graph.graph.variables.filter {
                        $0.isMeasured && $0.id != cause.id && $0.id != outcome.id
                    }
                    if !candidates.isEmpty {
                        Section("Adjust for") {
                            ForEach(candidates) { variable in
                                Toggle(variable.name, isOn: adjustment(variable.id))
                            }
                        }
                    }
                }
                Section("Selected analysis") {
                    if let failure {
                        Text(failure)
                    } else if let form = transfer, let request = form.request, let regression = form.regression,
                        let choice = analysis?.current, let power = choice.power
                    {
                        Text(regression.explanation)
                        LabeledContent("Expected gain", value: StudyText.points(request.assumptions.gain))
                        LabeledContent("SD of outcome", value: StudyText.points(request.assumptions.spread))
                        LabeledContent("Power", value: StudyText.percent(power))
                        LabeledContent(
                            "People for \(StudyText.entered(request.targetPercent))% power",
                            value: choice.peopleNeeded.map(StudyText.count) ?? "Over 100,000")
                        Text("The planner uses a one-sided test at 0.025 and keeps your uncertain gain setting.")
                            .foregroundStyle(.secondary)
                    } else if let analysis {
                        if analysis.impossible != nil {
                            Text("The effects explain more variation than the model allows. Check the graph file.")
                        } else if !analysis.current.isValid {
                            Text(
                                analysis.hasAnswer
                                    ? "This choice does not estimate the total effect. Change the adjustments."
                                    : "Adjusting for the measured variables cannot identify this effect. Another analysis may work."
                            )
                        } else {
                            Text("The total effect is too small to plan a regression.")
                        }
                    } else {
                        ProgressView("Checking the graph…")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Plan from a graph")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Plan this study") {
                        guard let transfer else { return }
                        inputs = transfer
                        dismiss()
                    }
                    .accessibilityIdentifier("transferStudy")
                    .disabled(transfer == nil)
                }
            }
        }
        #if os(macOS)
            .frame(minWidth: 440, idealWidth: 520, minHeight: 480, idealHeight: 740)
        #endif
        .onAppear { if graph == nil && failure == nil { loadExample() } }
        .task(id: graph) {
            guard let snapshot = graph else { return }
            do {
                let result = try await analyst.analyze(snapshot)
                guard !Task.isCancelled, snapshot == graph else { return }
                analysis = result
            } catch {
                guard !Task.isCancelled, snapshot == graph else { return }
                failure = "Could not calculate the analysis. Check the graph and its effects."
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let data = try file.read(upToCount: GraphFile.largestFile + 1) ?? Data()
                let opened = try GraphFile.read(data)
                guard opened.inputs.problems.isEmpty else {
                    reset(error: "Choose a graph with a measured cause and outcome, a valid size and a target.")
                    return
                }
                reset(opened.inputs, note: opened.note)
            } catch {
                reset(error: "Could not open this graph. Check the format and the 1,000,000-byte limit.")
            }
        }
    }

    private func loadExample() {
        do { reset(try .tutoring()) } catch { reset(error: "Could not open the tutoring example.") }
    }

    private func reset(_ next: CausalInputs? = nil, note: String? = nil, error: String? = nil) {
        if graph != next { analysis = nil }
        graph = next
        self.note = note
        failure = error
    }

    private func adjustment(_ id: Int) -> Binding<Bool> {
        Binding(
            get: { graph?.adjusted.contains(id) == true },
            set: { selected in
                do { reset(try graph?.applying(.adjust(id, selected)), note: note) } catch {
                    reset(error: "Could not change the adjustment.")
                }
            })
    }
}
