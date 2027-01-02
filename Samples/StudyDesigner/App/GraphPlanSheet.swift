import SwiftUI
import UniformTypeIdentifiers

struct GraphPlanSheet: View {
    private enum Page: String, CaseIterable {
        case study = "Study", graph = "Graph", edit = "Edit", compare = "Compare"
    }

    @Binding var inputs: StudyInputs
    @Environment(\.dismiss) private var dismiss
    @State private var analyst = CausalAnalyst()
    @Binding var draft: GraphDraft
    @State private var pending: OpenedGraph?
    @State private var item: GraphItem?
    @State private var exporting = false
    @State private var document: GraphDocument?
    @State private var result: CausalAnalysis?
    @State private var page = Page.study
    @FocusState private var focused: CausalInputs.Field?
    @State private var importing = false
    @State private var failure: String?
    @State private var alert: String?

    private var graph: CausalInputs? { draft.editor?.inputs }
    private var analysis: CausalAnalysis? {
        guard let result, result.inputs == graph else { return nil }
        return result
    }
    private var transfer: StudyInputs? {
        guard draft.editor?.drag == nil else { return nil }
        return analysis?.plan(from: inputs)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("View", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                if page == .graph, let editor = Binding($draft.editor) {
                    graphPage(editor)
                } else {
                    Form {
                        if page == .study || page == .edit { sources }
                        if let graph {
                            if page == .edit {
                                GraphControls(graph: graph.graph, item: $item)
                            } else {
                                if page == .study { question(graph) }
                                results(graph)
                                if page == .study { adjustments(graph) }
                            }
                        } else if let failure {
                            Text(failure)
                        }
                    }
                    .formStyle(.grouped)
                    .scrollDismissesKeyboard(.interactively)
                    .id(page)
                }
            }
            .navigationDestination(isPresented: Binding(get: { item != nil }, set: { if !$0 { item = nil } })) {
                if let item, let graph {
                    GraphItemForm(item: item, graph: graph.graph) { change in
                        try draft.editor?.edit(change)
                    }
                }
            }
            #if os(iOS)
                .navigationTitle("Study")
                .navigationBarTitleDisplayMode(.inline)
            #else
                .navigationTitle("Plan from a graph")
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.accessibilityIdentifier("closeGraph")
                }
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
        .onAppear { if draft.editor == nil && failure == nil { loadExample() } }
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
                replace(with: try GraphFile.read(data))
            } catch let error as GraphFileError {
                alert = error.problem.message
            } catch {
                alert = "Could not read this file. Check that it is available."
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "Study graph") {
            result in
            switch result {
            case .success:
                if let snapshot = document?.inputs { draft.markSaved(snapshot) }
            case .failure:
                alert = "Could not save the graph. Choose another location and try again."
            }
            document = nil
        }
        .alert(
            "Replace the graph and discard unsaved changes?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { next in
            Button("Discard changes", role: .destructive) { load(next) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Graph", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK") { alert = nil }
        } message: {
            Text(alert ?? "")
        }
    }

    @ViewBuilder private var history: some View {
        Button("Undo", systemImage: "arrow.uturn.backward") { draft.undo() }
            .keyboardShortcut("z")
            .accessibilityIdentifier("undoGraph")
            .disabled(draft.editor?.canUndo != true)
        Button("Redo", systemImage: "arrow.uturn.forward") { draft.redo() }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .accessibilityIdentifier("redoGraph")
            .disabled(draft.editor?.canRedo != true)
    }

    private func graphPage(_ editor: Binding<GraphEditor>) -> some View {
        let current = editor.wrappedValue
        return VStack(spacing: 4) {
            HStack(spacing: 12) {
                Button("Add variable", systemImage: "plus") { item = .variable(nil) }
                    .disabled(current.inputs.graph.variables.count >= StudyGraph.mostVariables)
                Button("Arrange graph", systemImage: "rectangle.3.group") { edit(.arrange) }
                Button("Edit selection", systemImage: "pencil") { item = current.selectedItem }
                    .accessibilityIdentifier("editSelection")
                    .disabled(current.selectedItem == nil)
                Button("Remove selection", systemImage: "trash", role: .destructive) {
                    if let removal = current.selection.removal { edit(removal) }
                }
                .accessibilityIdentifier("removeSelection")
                .disabled(current.selection.removal == nil || current.drag != nil)
                Spacer()
                history
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
            .controlSize(.large)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Causal graph").font(.headline)
                        if current.inputs.graph.variables.isEmpty {
                            Text("Add a variable to start the graph.")
                        } else {
                            GraphDiagram(editor: editor, analysis: analysis, reader: reader, item: $item, alert: $alert)
                        }
                        results(current.inputs)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
            }
        }
    }

    @ViewBuilder private func results(_ graph: CausalInputs) -> some View {
        if let analysis {
            if let warning = analysis.effectWarning {
                Text(warning).accessibilityIdentifier("effectWarning")
            } else if page == .compare && analysis.hasAnswer {
                comparisons(analysis)
            } else {
                if !analysis.current.isValid { problems(analysis) }
                if page == .study { estimates(analysis) }
            }
            if page == .graph { predictions(analysis) }
        } else if !graph.problems.isEmpty {
            Text("Complete the question on Study before comparing analyses.")
        } else if let failure {
            Text(failure)
        } else {
            ProgressView("Checking the graph…")
        }
    }

    private var sources: some View {
        Section {
            HStack(spacing: 20) {
                Menu("File", systemImage: "folder") {
                    Button("New graph") {
                        do {
                            let blank = try CausalInputs(graph: StudyGraph(variables: [], arrows: []))
                            replace(with: OpenedGraph(inputs: blank, note: nil))
                        } catch { alert = "Could not start a graph." }
                    }
                    Button("Use tutoring example") { loadExample() }
                    Button("Open graph file…") { importing = true }
                        .keyboardShortcut("o")
                    Button("Save graph as…") { save() }
                        .keyboardShortcut("s")
                        .disabled(graph == nil)
                }
                .labelStyle(.titleAndIcon)
                .accessibilityIdentifier("graphFile")
                Spacer()
                Button("Save graph as…", systemImage: "square.and.arrow.up") { save() }
                    .accessibilityIdentifier("saveGraph")
                    .disabled(graph == nil)
                history
            }
            .controlSize(.large)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            if page == .edit {
                Button("Arrange graph", systemImage: "rectangle.3.group") { edit(.arrange) }
                    .disabled(graph == nil)
            }
            if let note = draft.note { Text(note) }
        } footer: {
            if draft.hasChanges { Text("Unsaved changes. Save a copy before closing this window.") }
        }
    }

    private func save() {
        guard let graph else { return }
        guard !draft.hasInvalidText else {
            alert = "Enter numbers for people and target power, or leave those fields blank."
            return
        }
        document = GraphDocument(graph)
        exporting = true
    }

    private func question(_ graph: CausalInputs) -> some View {
        Section("Question") {
            variablePicker("Cause", graph.causeChoices, graph.cause, GraphEdit.cause)
            variablePicker("Outcome", graph.outcomeChoices, graph.outcome, GraphEdit.outcome)
            switch (graph.cause, graph.outcome) {
            case (nil, nil): Text("Choose the cause and the outcome.")
            case (nil, _): Text("Choose the cause.")
            case (_, nil): Text("Choose the outcome.")
            default: EmptyView()
            }
            if [graph.cause, graph.outcome].compactMap({ $0 }).contains(where: {
                graph.graph.variable($0)?.isMeasured == false
            }) {
                Text(
                    "The cause and outcome must both be measured. Change the measured variables below or choose another variable."
                )
            }
            number("People", .people, $draft.people, GraphEdit.people)
            if graph.problems.contains(.people) { Text("Enter a whole number from 20 to 100,000.") }
            number("Target power (%)", .targetPercent, $draft.target, GraphEdit.targetPercent)
            if graph.problems.contains(.targetPercent) { Text("Enter a target above 2.5% and at most 99.9%.") }
        }
    }

    private func variablePicker(
        _ title: String, _ choices: [GraphVariable], _ selected: Int?, _ change: @escaping (Int?) -> GraphEdit
    ) -> some View {
        Picker(title, selection: Binding(get: { selected }, set: { edit(change($0)) })) {
            Text("Choose").tag(nil as Int?)
            ForEach(choices) { variable in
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
                        edit(change(GraphDraft.number(value)))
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
                        isOn: Binding(get: { variable.isMeasured }, set: { edit(.measure(variable.id, $0)) })
                    )
                    .accessibilityIdentifier("measured-\(variable.id)")
                }
            }
        } footer: {
            Text("Turn off a variable to see what happens if you cannot measure it.")
        }
    }

    private func loadExample() {
        do { replace(with: OpenedGraph(inputs: try .tutoring(), note: nil)) } catch {
            failure = "Could not open the tutoring example."
        }
    }

    private func replace(with next: OpenedGraph) {
        if draft.hasChanges { pending = next } else { load(next) }
    }

    private func load(_ next: OpenedGraph) {
        draft.load(next)
        page = next.inputs.graph.variables.count < 2 ? .edit : .study
    }

    private func edit(_ change: GraphEdit) {
        do { try draft.editor?.edit(change) } catch let problem as GraphProblem { alert = problem.message } catch {
            alert = "Could not apply this change to the graph."
        }
    }

    private func estimates(_ analysis: CausalAnalysis) -> some View {
        let choice = analysis.current
        return Section {
            Text(choice.title(in: analysis.inputs.graph)).font(.headline)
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
                if page != .graph || analysis.current.faults.count > 1 {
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
                Text("No adjustment using the measured variables identifies the total effect.")
                if analysis.frontDoor == nil && !analysis.effectArrows.isEmpty {
                    Text("Another analysis may work. This page does not check every method.")
                }
            }
        }
        if let answer = analysis.frontDoor {
            frontDoor(answer, graph: analysis.inputs.graph)
        }
        if !analysis.remedies.isEmpty {
            Section {
                ForEach(analysis.remedies.indices, id: \.self) { i in
                    let remedy = analysis.remedies[i]
                    VStack(alignment: .leading, spacing: 5) {
                        Button(analysis.action(remedy)) {
                            draft.editor?.apply(remedy.inputs, to: analysis.inputs)
                            page = .study
                        }
                        Text("\(remedy.choice.title(in: remedy.inputs.graph)) · \(remedy.choice.sizeLabel)")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(analysis.frontDoor == nil ? "Change the study design" : "Other ways to answer the question")
            } footer: {
                Text(
                    "These changes apply to the proposed study. Random assignment removes arrows into the cause. Consider whether the design is feasible and ethical. Use Undo on Study to reverse a change."
                )
            }
        }
    }

    private func frontDoor(_ answer: FrontDoorAnalysis, graph: StudyGraph) -> some View {
        Section {
            Text(
                "Fit each regression to predict the variable on the left. Keep the named coefficients. The values shown are what the graph predicts in a large study."
            )
            ForEach(answer.regressions, id: \.response) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.equation(in: graph)).font(.body.monospaced())
                    Text(row.keep(in: graph)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Text(answer.explanation).accessibilityIdentifier("frontDoorEstimate")
            Text(answer.assumptions(in: graph))
            Text("Study Designer cannot calculate a sample size for this method or send it to the planner.")
                .foregroundStyle(.secondary)
        } header: {
            Text("Front-door analysis").font(.headline)
        }
    }

    private func comparisons(_ analysis: CausalAnalysis) -> some View {
        return Section {
            Text(
                "Choose a row to inspect it. Valid choices come first, ordered by the number of people needed for \(draft.target)% power."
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
                draft.editor?.apply(changed, to: graph)
                page = .study
            } catch { alert = "Could not change the adjustment." }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(choice.title(in: graph.graph)).font(.headline)
                    Text(choice.sizeLabel)
                    if let finds = choice.finds, let power = choice.power {
                        Text(
                            "Estimate \(StudyText.amount(finds)) · \(StudyText.percent(power)) power at \(draft.people) people"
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
