import SwiftUI

struct GraphControls: View {
    let graph: StudyGraph
    @Binding var item: GraphItem?

    var body: some View {
        Section {
            Button("Add variable", systemImage: "plus") { item = .variable(nil) }
                .accessibilityIdentifier("addVariable")
                .disabled(graph.variables.count >= StudyGraph.mostVariables)
            ForEach(graph.variables) { variable in
                Button {
                    item = .variable(variable)
                } label: {
                    LabeledContent(variable.name, value: variable.isMeasured ? "Measured" : "Hidden")
                }
                .accessibilityIdentifier("variable-\(variable.id)")
            }
        } header: {
            Text("Variables · \(graph.variables.count) of \(StudyGraph.mostVariables)")
        } footer: {
            Text("Choose a variable to rename or remove it. Set the question and measured variables on Study.")
        }
        Section {
            Button("Add arrow", systemImage: "arrow.right") { item = .arrow(nil) }
                .accessibilityIdentifier("addArrow")
                .disabled(graph.variables.count < 2)
            ForEach(graph.arrows.indices, id: \.self) { index in
                let arrow = graph.arrows[index]
                Button {
                    item = .arrow(arrow)
                } label: {
                    LabeledContent(
                        "\(graph.name(arrow.from)) → \(graph.name(arrow.to))",
                        value: GraphDraft.string(arrow.effect))
                }
                .accessibilityLabel(
                    "\(graph.name(arrow.from)) to \(graph.name(arrow.to)), effect \(GraphDraft.string(arrow.effect))"
                )
                .accessibilityIdentifier("arrow-\(arrow.from)-\(arrow.to)")
            }
        } header: {
            Text("Arrows")
        } footer: {
            Text("Choose an arrow to change its effect, reconnect it, reverse it or remove it.")
        }
    }
}

extension GraphEditor {
    var selectedItem: GraphItem? {
        switch selection {
        case .variable(let id): inputs.graph.variable(id).map { .variable($0) }
        case .arrow(let from, let to): inputs.graph.arrow(from: from, to: to).map { .arrow($0) }
        default: nil
        }
    }
}

enum GraphItem {
    case variable(GraphVariable?)
    case arrow(GraphArrow?)

    var title: String {
        switch self {
        case .variable(let variable): variable == nil ? "Add variable" : "Edit variable"
        case .arrow(let arrow): arrow == nil ? "Add arrow" : "Edit arrow"
        }
    }
}

struct GraphItemForm: View {
    let item: GraphItem
    let graph: StudyGraph
    let apply: (GraphEdit) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var from = 0
    @State private var to = 0
    @State private var effect = ""
    @State private var failure: String?

    init(item: GraphItem, graph: StudyGraph, apply: @escaping (GraphEdit) throws -> Void) {
        self.item = item
        self.graph = graph
        self.apply = apply
        switch item {
        case .variable(let variable):
            _name = State(initialValue: variable?.name ?? "")
        case .arrow(let arrow):
            _from = State(initialValue: arrow?.from ?? graph.variables.first?.id ?? 0)
            _to = State(initialValue: arrow?.to ?? graph.variables.dropFirst().first?.id ?? 0)
            _effect = State(initialValue: GraphDraft.string(arrow?.effect ?? StudyGraph.initialEffect))
        }
    }

    var body: some View {
        Form {
            switch item {
            case .variable(let variable):
                Section {
                    TextField("Variable name", text: $name)
                        .accessibilityIdentifier("variableName")
                        .autocorrectionDisabled()
                }
                if let variable {
                    Section {
                        Button("Remove variable", role: .destructive) { commit(.removeVariable(variable.id)) }
                    } footer: {
                        Text("Removing this variable also removes its arrows. Undo restores them together.")
                    }
                }
            case .arrow(let arrow):
                Section {
                    endpoint("From", $from)
                    endpoint("To", $to)
                    Button("Reverse direction", systemImage: "arrow.left.arrow.right") {
                        (from, to) = (to, from)
                    }
                    .accessibilityIdentifier("reverseArrow")
                }
                Section {
                    TextField("Effect", text: $effect)
                        .accessibilityIdentifier("arrowEffect")
                        .autocorrectionDisabled()
                } footer: {
                    Text(
                        "Enter a value from -2 to 2. This is the change in the second variable, in standard deviations, for one standard deviation more of the first, keeping its other causes fixed."
                    )
                }
                if let arrow {
                    Button("Remove arrow", role: .destructive) { commit(.removeArrow(arrow.from, arrow.to)) }
                }
            }
        }
        .formStyle(.grouped)
        .alert("Check the graph edit", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }))
        {
            Button("OK") { failure = nil }
        } message: {
            Text(failure ?? "")
        }
        .navigationTitle(item.title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") { save() }
                    .accessibilityIdentifier("applyGraphEdit")
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func endpoint(_ title: String, _ selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(graph.variables) { Text($0.name).tag($0.id) }
        }
        .pickerStyle(.menu)
    }

    private func save() {
        switch item {
        case .variable(let variable):
            commit(variable.map { .rename($0.id, name) } ?? .addNamedVariable(name))
        case .arrow(let arrow):
            guard let value = GraphDraft.number(effect) else {
                failure = GraphProblem.effectOutOfRange.message
                return
            }
            if let arrow {
                commit(.reconnect(arrow.from, arrow.to, from: from, to: to, effect: value))
            } else {
                commit(.addArrow(from, to, effect: value))
            }
        }
    }

    private func commit(_ edit: GraphEdit) {
        do {
            try apply(edit)
            dismiss()
        } catch let problem as GraphProblem {
            failure = problem.message
        } catch {
            failure = "Could not apply this edit."
        }
    }
}
