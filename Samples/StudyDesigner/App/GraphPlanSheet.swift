import SwiftUI
import UniformTypeIdentifiers

struct GraphPlanSheet: View {
    private enum Page: String, CaseIterable { case study = "Study", graph = "Graph", compare = "Compare" }

    @Binding var inputs: StudyInputs
    @Environment(\.dismiss) private var dismiss
    @State private var analyst = CausalAnalyst()
    @State private var editor: GraphEditor?
    @State private var result: CausalAnalysis?
    @State private var page = Page.study
    @State private var people = ""
    @State private var target = ""
    @FocusState private var focused: CausalInputs.Field?
    @State private var importing = false
    @State private var failure: String?
    @State private var note: String?
    @State private var alert: String?

    private var graph: CausalInputs? { editor?.inputs }
    private var analysis: CausalAnalysis? {
        guard let result, result.inputs == graph else { return nil }
        return result
    }
    private var transfer: StudyInputs? { analysis?.plan(from: inputs) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("View", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                Form {
                    if page == .study { sources }
                    if let graph {
                        if page == .study {
                            question(graph)
                        } else if page == .graph {
                            Section("Causal graph") {
                                GraphDiagram(inputs: graph, analysis: analysis)
                                    .listRowInsets(EdgeInsets(top: 10, leading: 4, bottom: 10, trailing: 4))
                            }
                        }
                        if let analysis {
                            if page == .compare {
                                comparisons(analysis)
                            } else {
                                if !analysis.current.isValid { problems(analysis) }
                                if page == .study { estimates(analysis) }
                                if page == .graph { predictions(analysis) }
                            }
                        } else if !graph.problems.isEmpty {
                            Text("Complete the question on Study before comparing analyses.")
                        } else if let failure {
                            Text(failure)
                        } else {
                            ProgressView("Checking the graph…")
                        }
                        if page == .study { adjustments(graph) }
                    } else if let failure {
                        Text(failure)
                    }
                }
                .formStyle(.grouped)
                .scrollDismissesKeyboard(.interactively)
                .id(page)
            }
            #if os(iOS)
                .navigationTitle("Study")
                .navigationBarTitleDisplayMode(.inline)
            #else
                .navigationTitle("Plan from a graph")
            #endif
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
            .frame(minWidth: 480, idealWidth: 640, minHeight: 480, idealHeight: 760)
        #endif
        .onAppear { if editor == nil && failure == nil { loadExample() } }
        .task(id: graph) {
            failure = nil
            guard let snapshot = graph, snapshot.problems.isEmpty else { return }
            do {
                try await Task.sleep(for: .milliseconds(120))
                let calculated = try await analyst.analyze(snapshot)
                guard !Task.isCancelled, snapshot == graph else { return }
                result = calculated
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
                guard opened.inputs.graph.variables.count >= 2 else {
                    alert = "Choose a graph with at least two variables."
                    return
                }
                load(opened.inputs, note: opened.note)
            } catch {
                alert = "Could not open this graph. Check the format and the 1,000,000-byte limit."
            }
        }
        .alert("Graph", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK") { alert = nil }
        } message: {
            Text(alert ?? "")
        }
    }

    private var sources: some View {
        Section {
            HStack {
                Menu("Open graph", systemImage: "folder") {
                    Button("Use tutoring example") { loadExample() }
                    Button("Open graph file…") { importing = true }
                }
                Spacer()
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    editor?.undo()
                    syncFields()
                }
                .disabled(editor?.canUndo != true)
                Button("Redo", systemImage: "arrow.uturn.forward") {
                    editor?.redo()
                    syncFields()
                }
                .disabled(editor?.canRedo != true)
            }
            .buttonStyle(.borderless)
            if let note { Text(note) }
        }
    }

    private func question(_ graph: CausalInputs) -> some View {
        Section("Question") {
            variablePicker("Cause", graph, graph.cause, GraphEdit.cause)
            variablePicker("Outcome", graph, graph.outcome, GraphEdit.outcome)
            if graph.problems.contains(.cause) || graph.problems.contains(.outcome) {
                Text("Choose a measured cause and outcome. You can change which variables are measured below.")
            }
            number("People", .people, $people, GraphEdit.people)
            if graph.problems.contains(.people) { Text("Enter a whole number from 20 to 100,000.") }
            number("Target power (%)", .targetPercent, $target, GraphEdit.targetPercent)
            if graph.problems.contains(.targetPercent) { Text("Enter a target above 2.5% and at most 99.9%.") }
        }
    }

    private func variablePicker(
        _ title: String, _ graph: CausalInputs, _ selected: Int?, _ change: @escaping (Int?) -> GraphEdit
    ) -> some View {
        Picker(title, selection: Binding(get: { selected }, set: { edit(change($0)) })) {
            if selected == nil { Text("Choose").tag(nil as Int?) }
            ForEach(graph.graph.variables.filter { $0.isMeasured || $0.id == selected }) { variable in
                Text(variable.name).tag(Optional(variable.id))
            }
        }
        .pickerStyle(.menu)
    }

    private func number(
        _ title: String, _ field: CausalInputs.Field, _ text: Binding<String>,
        _ change: @escaping (Double?) -> GraphEdit
    ) -> some View {
        HStack {
            Text(title).accessibilityHidden(true)
            Spacer()

            TextField(
                title,
                text: Binding(
                    get: { text.wrappedValue },
                    set: { value in
                        text.wrappedValue = value
                        let number =
                            Locale.current.decimalSeparator == ","
                            ? value.replacingOccurrences(of: ",", with: ".") : value
                        edit(change(Double(number)))
                    })
            )
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 130)
            .accessibilityLabel(title)
            .focused($focused, equals: field)
            .accessibilityIdentifier(field == .people ? "graphPeople" : "graphTarget")
            #if os(iOS)
                .keyboardType(.decimalPad)
            #endif
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = field }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func adjustments(_ graph: CausalInputs) -> some View {
        let candidates = graph.graph.variables.filter {
            $0.isMeasured && $0.id != graph.cause && $0.id != graph.outcome
        }
        if !candidates.isEmpty {
            Section("Adjust for") {
                ForEach(candidates) { variable in
                    Toggle(
                        variable.name,
                        isOn: Binding(
                            get: { graph.adjusted.contains(variable.id) },
                            set: { edit(.adjust(variable.id, $0)) }))
                }
            }
        }
        Section {
            DisclosureGroup("Measured variables") {
                ForEach(graph.graph.variables) { variable in
                    Toggle(
                        variable.name,
                        isOn: Binding(get: { variable.isMeasured }, set: { edit(.measure(variable.id, $0)) }))
                }
            }
        } footer: {
            Text("Turn off a variable to see what happens if you cannot measure it.")
        }
    }

    private func loadExample() {
        do { load(try .tutoring()) } catch { failure = "Could not open the tutoring example." }
    }

    private func load(_ next: CausalInputs, note: String? = nil) {
        editor = GraphEditor(next)
        self.note = note
        syncFields()
    }

    private func syncFields() {
        func string(_ value: Double) -> String {
            let text = String(value)
            return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
        }
        people = graph?.people.map(string) ?? ""
        target = graph?.targetPercent.map(string) ?? ""
    }

    private func edit(_ change: GraphEdit) {
        do { try editor?.edit(change) } catch { alert = "Could not apply this change to the graph." }
    }

    private func estimates(_ analysis: CausalAnalysis) -> some View {
        let choice = analysis.current
        return Section {
            Text(choice.title(in: analysis.inputs.graph)).font(.headline)
            if let problem = analysis.impossible {
                Text(
                    "The effects explain more than 99.9% of the variation in \(analysis.inputs.graph.name(problem.variable)). Check the effects in the file."
                )
            }
            if let total = analysis.effect, let finds = choice.finds {
                LabeledContent("Total effect", value: StudyText.amount(total))
                LabeledContent("Regression estimate", value: StudyText.amount(finds))
                Text("Both values use standard deviations of the outcome per standard deviation of the cause.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let power = choice.power {
                LabeledContent(choice.isValid ? "Power" : "Power for this estimate", value: StudyText.percent(power))
                if !choice.isValid {
                    Text("Even high power cannot correct a biased estimate.")
                } else if let target = analysis.inputs.targetPercent {
                    LabeledContent("For \(StudyText.entered(target))% power", value: choice.sizeLabel)
                }
            }
            if let transfer, let request = transfer.request, let regression = transfer.regression {
                Text(regression.explanation)
                LabeledContent("Expected gain", value: StudyText.points(request.assumptions.gain))
                LabeledContent("SD of outcome", value: StudyText.points(request.assumptions.spread))
                Text("The planner uses a one-sided test at 0.025 and keeps your uncertain gain setting.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Selected analysis")
        }
    }

    @ViewBuilder private func problems(_ analysis: CausalAnalysis) -> some View {
        Section("Why this choice fails") {
            ForEach(analysis.current.faults.indices, id: \.self) { i in
                let fault = analysis.current.faults[i]
                if page == .study || analysis.current.faults.count > 1 {
                    Text(analysis.explanation(fault))
                }
                if let title = analysis.correction(fault), let id = fault.fix {
                    Button(title) {
                        guard graph == analysis.inputs else { return }
                        edit(.adjust(id, !analysis.inputs.adjusted.contains(id)))
                    }
                    .accessibilityIdentifier("fix-\(id)")
                }
            }
            if !analysis.hasAnswer {
                Text(
                    "No adjustment using the measured variables identifies the total effect. Another analysis may work."
                )
            }
        }
        if !analysis.remedies.isEmpty {
            Section {
                ForEach(analysis.remedies.indices, id: \.self) { i in
                    let remedy = analysis.remedies[i]
                    VStack(alignment: .leading, spacing: 5) {
                        Button(analysis.action(remedy)) {
                            editor?.apply(remedy.inputs, to: analysis.inputs)
                            page = .study
                        }
                        Text("\(remedy.choice.title(in: remedy.inputs.graph)) · \(remedy.choice.sizeLabel)")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Change the study design")
            } footer: {
                Text(
                    "These changes apply to the proposed study. Random assignment removes arrows into the cause. Consider whether the design is feasible and ethical. Use Undo on Study to reverse a change."
                )
            }
        }
    }

    private func comparisons(_ analysis: CausalAnalysis) -> some View {
        return Section {
            Text(
                "Choose a row to inspect it. Valid choices come first, ordered by the number of people needed for \(target)% power."
            )
            if !analysis.hasAllChoices {
                Text("Partial list. Checked \(analysis.choices.count) of \(analysis.choiceCount) choices.")
            }
            ForEach(analysis.choices, id: \.adjusted) { choice in
                comparison(choice, analysis)
            }
        } header: {
            Text("Compare adjustments")
        }
    }

    private func comparison(_ choice: CausalChoice, _ analysis: CausalAnalysis) -> some View {
        let graph = analysis.inputs
        let selected = choice.adjusted == analysis.current.adjusted
        let key = choice.adjusted.isEmpty ? "none" : choice.adjusted.map(String.init).joined(separator: "-")
        return Button {
            do {
                let changed = try graph.replacing(graph: graph.graph, adjusted: Set(choice.adjusted))
                editor?.apply(changed, to: graph)
                page = .study
            } catch { alert = "Could not change the adjustment." }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(choice.title(in: graph.graph)).font(.headline)
                    Text(choice.sizeLabel)
                    if let finds = choice.finds, let power = choice.power {
                        Text(
                            "Estimate \(StudyText.amount(finds)) · \(StudyText.percent(power)) power at \(people) people"
                        )
                        .font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("choice-\(key)")
    }

    private func predictions(_ analysis: CausalAnalysis) -> some View {
        Section("Check the graph") {
            DisclosureGroup("Predicted independencies (\(analysis.predictions.count))") {
                if !analysis.hasAllPredictions { Text("Partial list. Only the first 100 predictions are shown.") }
                if analysis.predictions.isEmpty { Text("The graph predicts no independent pairs.") }
                ForEach(analysis.predictions.indices, id: \.self) { index in
                    Text(analysis.prediction(analysis.predictions[index]))
                }
            }
        }
    }
}
