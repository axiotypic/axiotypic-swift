import SwiftUI

struct StudyForm: View {
    @Binding var inputs: StudyInputs
    @State private var choosingGraph = false
    @FocusState private var focused: StudyInputs.Field?
    @Namespace private var labels
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            section("Study design", symbol: "person.2")
            Picker("Design", selection: $inputs.design) {
                ForEach(StudyDesign.allCases.filter { $0 != .regression || inputs.regression != nil }, id: \.self) {
                    design in
                    Text(design.name).tag(design)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("design")
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Plan from a graph…") {
                focused = nil
                choosingGraph = true
            }
            .accessibilityIdentifier("planFromGraph")
            .sheet(isPresented: $choosingGraph) { GraphPlanSheet(inputs: $inputs) }
            if inputs.design == .regression, let regression = inputs.regression {
                Text(regression.explanation).font(.callout)
            }
            input(.size, inputs.design.unit.capitalizedFirst, $inputs.size)
            input(.spread, inputs.design.spreadLabel, $inputs.spread)
            Divider()
            section("Expected effect", symbol: "plusminus")
            input(.gain, "Expected gain", $inputs.gain, hint: "Points")
            Toggle("Uncertain gain", isOn: $inputs.uncertain)
                .toggleStyle(.switch)
                .accessibilityIdentifier("uncertain")
            if inputs.uncertain {
                input(.gainSpread, "SD of plausible gains", $inputs.gainSpread)
            }
            Text(
                "SD means standard deviation. Enter the spread in points. If lower scores are better, enter the improvement as a positive gain."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            section("Decision rule", symbol: "scope")
            Picker("Claim", selection: $inputs.claim) {
                ForEach(StudyClaim.allCases, id: \.self) { claim in
                    Text(claim.name).tag(claim)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Claim")
            input(.level, "Significance level", $inputs.level)
            input(.target, "Target (%)", $inputs.target)
            Text(
                inputs.claim == .gainOrLoss
                    ? "Both directions count for power. The test uses half the significance level for each direction."
                    : "A one-sided test counts gains only. The significance level is the chance of finding a gain when there is no difference."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .textFieldStyle(.roundedBorder)
        .toolbar {
            #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    if focused != nil {
                        Button("Done") { focused = nil }
                    }
                }
            #endif
        }
    }

    private func section(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .foregroundStyle(.primary, .tint)
            .accessibilityAddTraits(.isHeader)
    }

    private func input(
        _ field: StudyInputs.Field, _ title: String, _ value: Binding<String>, hint: String = ""
    ) -> some View {
        let problem = inputs.problem(field)
        let layout =
            typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return VStack(alignment: .leading, spacing: 5) {
            layout {
                Text(title)
                    .accessibilityLabeledPair(role: .label, id: field, in: labels)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                TextField(title, text: value, prompt: Text(hint))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: typeSize.isAccessibilitySize ? nil : 104)
                    .focused($focused, equals: field)
                    .accessibilityLabeledPair(role: .content, id: field, in: labels)
                    .accessibilityLabel(title)
                    .accessibilityHint(problem ?? "")
                    .accessibilityIdentifier(String(describing: field))
                    #if os(iOS)
                        .keyboardType(field == .size ? .numberPad : .decimalPad)
                    #endif
            }
            if let problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(field == .gain && inputs.gain.isEmpty ? Color.secondary : .red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
